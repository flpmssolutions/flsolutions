/*
  Integra en analytics las filas validas de una carga (spec import-processing, design D1, D2, D4).

  Contrato:
    - Tenant = SESSION_CONTEXT('tenant_id'). La carga debe estar en 'ready_to_import'.
    - Pasa a 'processing' (confirmado aparte) y luego, en una sola transaccion:
        reservas (alta o actualizacion por ID de origen; filas con la misma huella no tocan nada),
        historial de estados con origen 'file', perfil de huesped, noches, derivacion de estados,
        disponibilidad de las unidades afectadas y KPIs del rango afectado.
    - Termina en 'completed' o 'completed_with_warnings' (si hubo filas rechazadas o duplicadas).
    - Ante un error inesperado deshace todo, deja la carga en 'failed' con 'processing_error'
      y relanza el error.
    - Nunca borra reservas que no vienen en el archivo.

  @as_of_utc: momento de referencia (por defecto, ahora). Permite tests con fecha fija.
  Prueba de fallo: SESSION_CONTEXT('test_fail_import') = 1 provoca un error despues de integrar
  las reservas. Solo afecta a la sesion que lo fija.
*/
CREATE PROCEDURE [analytics].[usp_upload_import]
    @upload_id INT,
    @as_of_utc DATETIME2(3) = NULL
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

    DECLARE @status_code VARCHAR(30), @mapping_version_id INT, @rows_rejected INT, @rows_duplicated INT;
    SELECT @status_code = [status_code], @mapping_version_id = [mapping_version_id],
           @rows_rejected = COALESCE([rows_rejected], 0), @rows_duplicated = COALESCE([rows_duplicated], 0)
    FROM [ops].[upload_batch]
    WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

    IF @status_code IS NULL
    BEGIN
        RAISERROR (N'La carga %d no existe.', 16, 1, @upload_id);
        RETURN;
    END;
    IF @status_code <> 'ready_to_import'
    BEGIN
        RAISERROR (N'La carga %d no está en estado "lista para importar".', 16, 1, @upload_id);
        RETURN;
    END;

    DECLARE @now_utc DATETIME2(3) = COALESCE(@as_of_utc, SYSUTCDATETIME());

    /* Paso a 'processing': se confirma por separado (fuera de la transaccion de integracion). */
    UPDATE [ops].[upload_batch]
    SET [status_code] = 'processing', [status_changed_at_utc] = @now_utc
    WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

    CREATE TABLE #row
    (
        [staging_reservation_id] BIGINT         NOT NULL,
        [source_row_number]      INT            NOT NULL,
        [row_hash]               BINARY(32)     NOT NULL,
        [source_system_code]     VARCHAR(30) COLLATE DATABASE_DEFAULT    NOT NULL,
        [source_reservation_id]  NVARCHAR(100) COLLATE DATABASE_DEFAULT  NOT NULL,
        [property_id]            INT            NOT NULL,
        [unit_id]                INT            NOT NULL,
        [status_code]            VARCHAR(30) COLLATE DATABASE_DEFAULT    NOT NULL,
        [booked_at_source]       DATETIME2(3)   NULL,
        [check_in]               DATE           NOT NULL,
        [check_out]              DATE           NOT NULL,
        [currency]               CHAR(3) COLLATE DATABASE_DEFAULT        NOT NULL,
        [total_amount]           DECIMAL(19, 4) NULL,
        [lodging_amount]         DECIMAL(19, 4) NULL,
        [discount_amount]        DECIMAL(19, 4) NULL,
        [tax_amount]             DECIMAL(19, 4) NULL,
        [commission_amount]      DECIMAL(19, 4) NULL,
        [nightly_provided]       BIT            NOT NULL,
        [guest_country_code]     CHAR(2) COLLATE DATABASE_DEFAULT        NULL,
        [guest_origin_city]      NVARCHAR(100) COLLATE DATABASE_DEFAULT  NULL,
        [age_band_code]          VARCHAR(10) COLLATE DATABASE_DEFAULT    NULL,
        [adults]                 TINYINT        NULL,
        [children]               TINYINT        NULL,
        -- Version guardada antes de esta carga (NULL si la reserva es nueva).
        [reservation_id]         INT            NULL,
        [old_row_hash]           BINARY(32)     NULL,
        [old_unit_id]            INT            NULL,
        [old_check_in]           DATE           NULL,
        [old_check_out]          DATE           NULL,
        [old_effective_status]   VARCHAR(30) COLLATE DATABASE_DEFAULT    NULL,
        [is_changed]             BIT            NOT NULL DEFAULT (0)
    );

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_upload_import];

        /* 1. Filas validas, normalizadas, con la version guardada de cada reserva. */
        INSERT INTO #row
            ([staging_reservation_id], [source_row_number], [row_hash], [source_system_code], [source_reservation_id],
             [property_id], [unit_id], [status_code], [booked_at_source], [check_in], [check_out], [currency],
             [total_amount], [lodging_amount], [discount_amount], [tax_amount], [commission_amount], [nightly_provided],
             [guest_country_code], [guest_origin_city], [age_band_code], [adults], [children])
        SELECT s.[staging_reservation_id], s.[source_row_number], s.[row_hash], s.[source_system_code], LTRIM(RTRIM(s.[source_reservation_id])),
               s.[property_id], s.[unit_id], s.[status_code], s.[booked_at_source], s.[check_in], s.[check_out], UPPER(s.[currency]),
               s.[total_amount], s.[lodging_amount], s.[discount_amount], s.[tax_amount], s.[commission_amount], COALESCE(s.[nightly_rate_provided], 0),
               UPPER(s.[guest_country_code]), s.[guest_origin_city], s.[age_band_code], s.[adults], s.[children]
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id AND s.[validation_status] = 'valid';

        /* Montos por noche -> totales de la reserva. */
        UPDATE #row
        SET [lodging_amount]    = [lodging_amount]    * DATEDIFF(DAY, [check_in], [check_out]),
            [discount_amount]   = [discount_amount]   * DATEDIFF(DAY, [check_in], [check_out]),
            [tax_amount]        = [tax_amount]        * DATEDIFF(DAY, [check_in], [check_out]),
            [commission_amount] = [commission_amount] * DATEDIFF(DAY, [check_in], [check_out])
        WHERE [nightly_provided] = 1;

        UPDATE w
        SET w.[reservation_id]       = r.[reservation_id],
            w.[old_row_hash]         = r.[row_hash],
            w.[old_unit_id]          = r.[unit_id],
            w.[old_check_in]         = r.[check_in],
            w.[old_check_out]        = r.[check_out],
            w.[old_effective_status] = r.[effective_status_code]
        FROM #row AS w
        INNER JOIN [analytics].[reservation] AS r
            ON r.[tenant_id] = @tenant_id
           AND r.[source_system_code] = w.[source_system_code]
           AND r.[source_reservation_id] = w.[source_reservation_id];

        UPDATE #row SET [is_changed] = 1 WHERE [reservation_id] IS NULL OR [old_row_hash] <> [row_hash];

        /* 2. Reservas modificadas: primero se borran sus noches (la FK de noches incluye la unidad). */
        DELETE n
        FROM [analytics].[reservation_night] AS n
        INNER JOIN #row AS w ON w.[reservation_id] = n.[reservation_id]
        WHERE n.[tenant_id] = @tenant_id AND w.[is_changed] = 1;

        UPDATE r
        SET r.[property_id]                     = w.[property_id],
            r.[unit_id]                         = w.[unit_id],
            r.[row_hash]                        = w.[row_hash],
            r.[booked_at_source]                = w.[booked_at_source],
            r.[check_in]                        = w.[check_in],
            r.[check_out]                       = w.[check_out],
            r.[currency]                        = w.[currency],
            r.[total_amount]                    = w.[total_amount],
            r.[lodging_amount]                  = w.[lodging_amount],
            r.[discount_amount]                 = w.[discount_amount],
            r.[tax_amount]                      = w.[tax_amount],
            r.[commission_amount]               = w.[commission_amount],
            r.[nightly_amounts_provided]        = w.[nightly_provided],
            r.[source_status_code]              = w.[status_code],
            r.[effective_status_changed_at_utc] = CASE WHEN r.[effective_status_code] <> w.[status_code] OR r.[effective_status_origin] <> 'file'
                                                       THEN @now_utc ELSE r.[effective_status_changed_at_utc] END,
            r.[effective_status_code]           = w.[status_code],
            r.[effective_status_origin]         = 'file',
            r.[last_upload_id]                  = @upload_id,
            r.[last_source_row_number]          = w.[source_row_number],
            r.[last_mapping_version_id]         = @mapping_version_id,
            r.[last_imported_at_utc]            = @now_utc,
            r.[updated_at_utc]                  = @now_utc
        FROM [analytics].[reservation] AS r
        INNER JOIN #row AS w ON w.[reservation_id] = r.[reservation_id]
        WHERE r.[tenant_id] = @tenant_id AND w.[is_changed] = 1;

        INSERT INTO [analytics].[reservation_status_history]
            ([tenant_id], [reservation_id], [from_status_code], [to_status_code], [origin], [source_changed_at], [recorded_at_utc], [upload_id])
        SELECT @tenant_id, w.[reservation_id], w.[old_effective_status], w.[status_code], 'file', NULL, @now_utc, @upload_id
        FROM #row AS w
        WHERE w.[reservation_id] IS NOT NULL AND w.[is_changed] = 1 AND w.[old_effective_status] <> w.[status_code];

        /* 3. Reservas nuevas. */
        INSERT INTO [analytics].[reservation]
            ([tenant_id], [property_id], [unit_id], [source_system_code], [source_reservation_id], [row_hash], [booked_at_source],
             [check_in], [check_out], [currency], [total_amount], [lodging_amount], [discount_amount], [tax_amount], [commission_amount],
             [nightly_amounts_provided], [source_status_code], [effective_status_code], [effective_status_origin], [effective_status_changed_at_utc],
             [last_upload_id], [last_source_row_number], [last_mapping_version_id], [last_imported_at_utc], [created_at_utc], [updated_at_utc])
        SELECT @tenant_id, w.[property_id], w.[unit_id], w.[source_system_code], w.[source_reservation_id], w.[row_hash], w.[booked_at_source],
               w.[check_in], w.[check_out], w.[currency], w.[total_amount], w.[lodging_amount], w.[discount_amount], w.[tax_amount], w.[commission_amount],
               w.[nightly_provided], w.[status_code], w.[status_code], 'file', @now_utc,
               @upload_id, w.[source_row_number], @mapping_version_id, @now_utc, @now_utc, @now_utc
        FROM #row AS w
        WHERE w.[reservation_id] IS NULL;

        UPDATE w
        SET w.[reservation_id] = r.[reservation_id]
        FROM #row AS w
        INNER JOIN [analytics].[reservation] AS r
            ON r.[tenant_id] = @tenant_id
           AND r.[source_system_code] = w.[source_system_code]
           AND r.[source_reservation_id] = w.[source_reservation_id]
        WHERE w.[reservation_id] IS NULL;

        INSERT INTO [analytics].[reservation_status_history]
            ([tenant_id], [reservation_id], [from_status_code], [to_status_code], [origin], [source_changed_at], [recorded_at_utc], [upload_id])
        SELECT @tenant_id, w.[reservation_id], NULL, w.[status_code], 'file', NULL, @now_utc, @upload_id
        FROM #row AS w
        WHERE w.[old_row_hash] IS NULL;

        IF CAST(SESSION_CONTEXT(N'test_fail_import') AS INT) = 1
            RAISERROR (N'Fallo simulado de importación (test_fail_import).', 16, 1);

        /* 4. Perfil minimo del huesped (solo filas con algun dato). */
        UPDATE g
        SET g.[country_code]   = w.[guest_country_code],
            g.[origin_city]    = w.[guest_origin_city],
            g.[age_band_code]  = ab.[age_band_code],
            g.[adults]         = w.[adults],
            g.[children]       = w.[children],
            g.[updated_at_utc] = @now_utc
        FROM [analytics].[guest_profile] AS g
        INNER JOIN #row AS w ON w.[reservation_id] = g.[reservation_id]
        LEFT JOIN [analytics].[age_band] AS ab ON ab.[age_band_code] = w.[age_band_code]
        WHERE g.[tenant_id] = @tenant_id AND w.[is_changed] = 1
          AND COALESCE(w.[guest_country_code], w.[guest_origin_city], w.[age_band_code], CAST(w.[adults] AS VARCHAR(3)), CAST(w.[children] AS VARCHAR(3))) IS NOT NULL;

        INSERT INTO [analytics].[guest_profile] ([tenant_id], [reservation_id], [country_code], [origin_city], [age_band_code], [adults], [children], [created_at_utc], [updated_at_utc])
        SELECT @tenant_id, w.[reservation_id], w.[guest_country_code], w.[guest_origin_city], ab.[age_band_code], w.[adults], w.[children], @now_utc, @now_utc
        FROM #row AS w
        LEFT JOIN [analytics].[age_band] AS ab ON ab.[age_band_code] = w.[age_band_code]
        WHERE w.[is_changed] = 1
          AND COALESCE(w.[guest_country_code], w.[guest_origin_city], w.[age_band_code], CAST(w.[adults] AS VARCHAR(3)), CAST(w.[children] AS VARCHAR(3))) IS NOT NULL
          AND NOT EXISTS (SELECT 1 FROM [analytics].[guest_profile] AS g WHERE g.[tenant_id] = @tenant_id AND g.[reservation_id] = w.[reservation_id]);

        /* 5. Noches de las reservas creadas o modificadas. */
        DECLARE @changed_reservations [analytics].[id_list];
        INSERT INTO @changed_reservations ([id]) SELECT DISTINCT [reservation_id] FROM #row WHERE [is_changed] = 1;

        EXEC [analytics].[usp_reservation_rebuild_nights] @reservation_ids = @changed_reservations;

        /* 6. Derivacion de estados por fechas (cambios con origen 'system'). */
        EXEC [analytics].[usp_reservation_refresh_effective_status] @as_of_utc = @now_utc;

        /* 7. Disponibilidad de las unidades afectadas (nueva y anterior, si hubo reasignacion). */
        DECLARE @affected_units [analytics].[id_list];
        INSERT INTO @affected_units ([id])
        SELECT [unit_id] FROM #row WHERE [is_changed] = 1
        UNION
        SELECT [old_unit_id] FROM #row WHERE [is_changed] = 1 AND [old_unit_id] IS NOT NULL;

        IF EXISTS (SELECT 1 FROM @affected_units)
            EXEC [analytics].[usp_unit_availability_rebuild] @unit_ids = @affected_units, @as_of_utc = @now_utc;

        /* 8. KPIs del rango afectado: meses completos desde la fecha mas temprana tocada
              (estadia vieja o nueva, fecha de reserva) hasta la mas tardia (incluido hoy, por las
              cancelaciones registradas hoy). */
        DECLARE @kpi_from DATE, @kpi_to DATE;
        SELECT @kpi_from = MIN(d.[d]), @kpi_to = MAX(d.[d])
        FROM #row AS w
        CROSS APPLY (VALUES (w.[check_in]), (w.[check_out]), (w.[old_check_in]), (w.[old_check_out]), (CAST(w.[booked_at_source] AS DATE))) AS d ([d])
        WHERE w.[is_changed] = 1 AND d.[d] IS NOT NULL;

        IF @kpi_from IS NOT NULL
        BEGIN
            DECLARE @today DATE = CAST(@now_utc AS DATE);
            SET @kpi_from = DATEFROMPARTS(YEAR(@kpi_from), MONTH(@kpi_from), 1);
            SET @kpi_to   = EOMONTH(CASE WHEN @kpi_to > @today THEN @kpi_to ELSE @today END);
            EXEC [analytics].[usp_kpi_refresh] @from_date = @kpi_from, @to_date = @kpi_to;
        END;

        /* 9. Cierre. */
        UPDATE s
        SET s.[validation_status] = 'integrated'
        FROM [staging].[reservation] AS s
        WHERE s.[tenant_id] = @tenant_id AND s.[upload_id] = @upload_id AND s.[validation_status] = 'valid';

        UPDATE [ops].[upload_batch]
        SET [status_code]           = CASE WHEN @rows_rejected + @rows_duplicated > 0 THEN 'completed_with_warnings' ELSE 'completed' END,
            [rows_accepted]         = (SELECT COUNT(*) FROM #row),
            [status_changed_at_utc] = @now_utc,
            [completed_at_utc]      = @now_utc
        WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_upload_import];

        IF XACT_STATE() <> -1
            UPDATE [ops].[upload_batch]
            SET [status_code] = 'failed', [error_code] = 'processing_error',
                [status_changed_at_utc] = SYSUTCDATETIME(), [completed_at_utc] = SYSUTCDATETIME()
            WHERE [tenant_id] = @tenant_id AND [upload_id] = @upload_id;

        THROW;
    END CATCH;
END;
GO
