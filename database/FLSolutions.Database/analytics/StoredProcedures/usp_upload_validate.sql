/*
  Valida las filas de staging de una carga (spec import-processing, design D1-D3).

  Contrato:
    - Tenant = SESSION_CONTEXT('tenant_id'); falla si no hay tenant o la carga no es de ese tenant.
    - La carga debe estar en 'validating'. Termina en 'ready_to_import' (hay filas validas)
      o 'failed' (ninguna fila valida). Cada transicion la audita tr_upload_batch_status_history.
    - Repetible: borra los errores previos de la carga y vuelve a validar todas sus filas.
    - Mensajes de error tomados del catalogo (nunca con valores de la fila).

  Errores de precondicion: RAISERROR (no THROW) y XACT_ABORT OFF, para no condenar la
  transaccion del llamador (la API o tSQLt).
*/
CREATE PROCEDURE [analytics].[usp_upload_validate]
    @upload_id INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @tenant_id INT = CAST(SESSION_CONTEXT(N'tenant_id') AS INT);
    IF @tenant_id IS NULL
    BEGIN
        RAISERROR (N'No hay tenant fijado en el contexto de la sesión.', 16, 1);
        RETURN;
    END;

    DECLARE @status_code VARCHAR(30);
    SELECT @status_code = [status_code]
    FROM [ops].[upload_batch]
    WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

    IF @status_code IS NULL
    BEGIN
        RAISERROR (N'La carga %d no existe.', 16, 1, @upload_id);
        RETURN;
    END;
    IF @status_code <> 'validating'
    BEGIN
        RAISERROR (N'La carga %d no está en estado "validando".', 16, 1, @upload_id);
        RETURN;
    END;

    CREATE TABLE #err
    (
        [source_row_number] INT           NOT NULL,
        [column_name]       NVARCHAR(200) COLLATE DATABASE_DEFAULT NOT NULL,
        [error_code]        VARCHAR(40) COLLATE DATABASE_DEFAULT   NOT NULL
    );

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_upload_validate];

        /*
          0. Reiniciar una validacion anterior.
          Se conservan los errores de lectura que deja el lector .NET antes de validar ('invalid_date' e
          'invalid_amount': una fecha o un monto que no se pudo interpretar llega a staging como NULL, y
          solo el lector sabe que la celda tenia algo). Esas filas quedan invalidas.
        */
        DELETE FROM [ops].[upload_row_error]
        WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id
          AND [error_code] <> 'invalid_date' AND [error_code] <> 'invalid_amount';

        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT e.[source_row_number], COALESCE(e.[column_name], N''), e.[error_code]
        FROM [ops].[upload_row_error] AS e
        WHERE e.[tenant_id] = @tenant_id AND e.[upload_id] = @upload_id;

        UPDATE [staging].[reservation]
        SET [validation_status] = 'pending', [property_id] = NULL, [unit_id] = NULL
        WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

        /* 1. Obligatorios (salvo que el lector ya haya informado un error en esa misma celda). */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], c.[column_name], 'missing_required_value'
        FROM [staging].[reservation] AS s
        CROSS APPLY (VALUES
            (N'source_reservation_id', CASE WHEN NULLIF(LTRIM(RTRIM(s.[source_reservation_id])), N'') IS NULL THEN 1 ELSE 0 END),
            (N'check_in',              CASE WHEN s.[check_in]  IS NULL THEN 1 ELSE 0 END),
            (N'check_out',             CASE WHEN s.[check_out] IS NULL THEN 1 ELSE 0 END),
            (N'currency',              CASE WHEN s.[currency]  IS NULL THEN 1 ELSE 0 END)
        ) AS c ([column_name], [is_missing])
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id AND c.[is_missing] = 1
          AND NOT EXISTS (SELECT 1 FROM #err AS e WHERE e.[source_row_number] = s.[source_row_number] AND e.[column_name] = c.[column_name]);

        /* 2. Rango de fechas (estadias de mas de 400 noches se consideran dato invalido). */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], N'check_out', 'invalid_date_range'
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id
          AND s.[check_in] IS NOT NULL AND s.[check_out] IS NOT NULL
          AND (s.[check_out] <= s.[check_in] OR DATEDIFF(DAY, s.[check_in], s.[check_out]) > 400);

        /* 3. Moneda: tres letras. */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], N'currency', 'invalid_currency'
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id
          AND s.[currency] IS NOT NULL
          AND (LEN(s.[currency]) <> 3 OR UPPER(s.[currency]) COLLATE Latin1_General_BIN LIKE '%[^A-Z]%');

        /* 4. Montos negativos. */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], c.[column_name], 'invalid_amount'
        FROM [staging].[reservation] AS s
        CROSS APPLY (VALUES
            (N'total_amount',      s.[total_amount]),
            (N'lodging_amount',    s.[lodging_amount]),
            (N'discount_amount',   s.[discount_amount]),
            (N'tax_amount',        s.[tax_amount]),
            (N'commission_amount', s.[commission_amount])
        ) AS c ([column_name], [amount])
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id AND c.[amount] < 0;

        /* 5. Estado traducido al catalogo. */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], N'status_code', 'unknown_status'
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id
          AND NOT EXISTS (SELECT 1 FROM [analytics].[reservation_status] AS rs WHERE rs.[status_code] = s.[status_code]);

        /* 6. Unidad: correspondencia registrada; si no, nombre exacto de una unica unidad activa. */
        UPDATE s
        SET s.[unit_id]     = COALESCE(m.[unit_id], n.[unit_id]),
            s.[property_id] = COALESCE(m.[property_id], n.[property_id])
        FROM [staging].[reservation] AS s
        OUTER APPLY
        (
            SELECT TOP (1) r.[unit_id], r.[property_id]
            FROM [ops].[unit_source_ref] AS r
            WHERE r.[tenant_id] = s.[tenant_id]
              AND r.[source_system_code] = s.[source_system_code]
              AND r.[source_unit_ref] = LTRIM(RTRIM(s.[source_unit_ref]))
        ) AS m
        OUTER APPLY
        (
            SELECT MIN(u.[unit_id]) AS [unit_id], MIN(u.[property_id]) AS [property_id]
            FROM [ops].[unit] AS u
            WHERE u.[tenant_id] = s.[tenant_id]
              AND u.[status_code] = 'active'
              AND u.[name] = LTRIM(RTRIM(s.[source_unit_ref]))
            HAVING COUNT(*) = 1
        ) AS n
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id;

        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], N'source_unit_ref', 'unknown_unit'
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id AND s.[unit_id] IS NULL;

        /* 7. Cotizacion cuando la moneda difiere de la de la propiedad (D8). */
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT s.[source_row_number], N'currency', 'missing_fx_rate'
        FROM [staging].[reservation] AS s
        INNER JOIN [ops].[property] AS p
            ON p.[tenant_id] = s.[tenant_id] AND p.[property_id] = s.[property_id]
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id
          AND s.[check_in] IS NOT NULL
          AND LEN(s.[currency]) = 3
          AND UPPER(s.[currency]) <> p.[currency]
          AND NOT EXISTS (SELECT 1 FROM #err AS e WHERE e.[source_row_number] = s.[source_row_number] AND e.[column_name] = N'currency')
          AND NOT EXISTS
          (
              SELECT 1
              FROM [analytics].[fx_rate_daily] AS f
              WHERE f.[rate_type_code] = 'official'
                AND f.[quality_status] <> 'suspect'
                AND f.[effective_date] <= s.[check_in]
                AND ((f.[from_currency] = UPPER(s.[currency]) AND f.[to_currency] = p.[currency])
                  OR (f.[from_currency] = p.[currency] AND f.[to_currency] = UPPER(s.[currency])))
          );

        /* 8. Repetidas en el mismo archivo, solo entre filas sin otros errores: gana la primera. */
        ;WITH [candidates] AS
        (
            SELECT s.[source_row_number],
                   ROW_NUMBER() OVER (PARTITION BY LTRIM(RTRIM(s.[source_reservation_id])) ORDER BY s.[source_row_number]) AS [rn]
            FROM [staging].[reservation] AS s
            WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id
              AND NOT EXISTS (SELECT 1 FROM #err AS e WHERE e.[source_row_number] = s.[source_row_number])
        )
        INSERT INTO #err ([source_row_number], [column_name], [error_code])
        SELECT c.[source_row_number], N'source_reservation_id', 'duplicate_row'
        FROM [candidates] AS c
        WHERE c.[rn] > 1;

        /* Errores por fila con mensaje seguro del catalogo (los que ya estaban guardados no se repiten). */
        INSERT INTO [ops].[upload_row_error] ([tenant_id], [upload_id], [source_row_number], [column_name], [error_code], [message], [suggested_action])
        SELECT DISTINCT @tenant_id, @upload_id, e.[source_row_number], e.[column_name], e.[error_code], c.[default_message], c.[suggested_action]
        FROM #err AS e
        INNER JOIN [ops].[upload_error_code] AS c ON c.[error_code] = e.[error_code]
        WHERE NOT EXISTS
        (
            SELECT 1
            FROM [ops].[upload_row_error] AS x
            WHERE x.[tenant_id] = @tenant_id AND x.[upload_id] = @upload_id
              AND x.[source_row_number] = e.[source_row_number]
              AND COALESCE(x.[column_name], N'') = e.[column_name]
              AND x.[error_code] = e.[error_code]
        );

        UPDATE s
        SET s.[validation_status] = CASE WHEN EXISTS (SELECT 1 FROM #err AS e WHERE e.[source_row_number] = s.[source_row_number]) THEN 'invalid' ELSE 'valid' END
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id;

        /* Totales y transicion. */
        DECLARE @rows_read INT, @rows_valid INT, @rows_duplicated INT, @rows_rejected INT;
        SELECT @rows_read  = COUNT(*),
               @rows_valid = SUM(CASE WHEN [validation_status] = 'valid' THEN 1 ELSE 0 END)
        FROM [staging].[reservation]
        WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

        SELECT @rows_duplicated = COUNT(DISTINCT [source_row_number]) FROM #err WHERE [error_code] = 'duplicate_row';
        SELECT @rows_rejected   = COUNT(DISTINCT [source_row_number]) FROM #err WHERE [error_code] <> 'duplicate_row';

        UPDATE [ops].[upload_batch]
        SET [status_code]           = CASE WHEN COALESCE(@rows_valid, 0) > 0 THEN 'ready_to_import' ELSE 'failed' END,
            [rows_read]             = @rows_read,
            [rows_accepted]         = NULL,
            [rows_rejected]         = @rows_rejected,
            [rows_duplicated]       = @rows_duplicated,
            [status_changed_at_utc] = SYSUTCDATETIME(),
            [completed_at_utc]      = CASE WHEN COALESCE(@rows_valid, 0) > 0 THEN NULL ELSE SYSUTCDATETIME() END
        WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_upload_validate];
        THROW;
    END CATCH;
END;
GO
