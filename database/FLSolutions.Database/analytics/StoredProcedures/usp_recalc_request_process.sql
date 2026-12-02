/*
  Atiende un pedido de recalculo dejado por el portal (portal-config D3, portal-uploads D7).

  Alcance: la propiedad del pedido, o todo el tenant si property_id es NULL.
    1. Unidades que ya no se alquilan (unidad o propiedad desactivada): se quitan sus noches
       'available' derivadas desde hoy en adelante, para que dejen de contar como disponibles.
       Su historia y sus noches ocupadas no se tocan.
    2. Unidades activas: se reconstruye su calendario (usp_unit_availability_rebuild).
    3. KPIs: se recalcula todo el rango con disponibilidad o KPIs del tenant.
  Marca el pedido como 'done'. Si falla, deshace todo, lo deja 'failed' con el motivo y relanza el error.

  Tenant = SESSION_CONTEXT('tenant_id'). Solo lo ejecuta app_job. Repetible: un pedido que ya no
  esta pendiente no hace nada.
  @as_of_utc: momento de referencia para "hoy" (por defecto, ahora). Permite tests con fecha fija.
*/
CREATE PROCEDURE [analytics].[usp_recalc_request_process]
    @recalc_request_id INT,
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

    DECLARE @now_utc DATETIME2(3) = COALESCE(@as_of_utc, SYSUTCDATETIME());
    DECLARE @property_id INT, @status_code VARCHAR(20);
    SELECT @property_id = [property_id], @status_code = [status_code]
    FROM [ops].[recalc_request]
    WHERE [tenant_id] = @tenant_id AND [recalc_request_id] = @recalc_request_id;

    IF @status_code IS NULL
    BEGIN
        RAISERROR (N'El pedido de recálculo %d no existe.', 16, 1, @recalc_request_id);
        RETURN;
    END;
    IF @status_code <> 'pending'
        RETURN;

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_recalc_request];

        /* 1. Unidades que ya no se alquilan: dejan de estar disponibles desde hoy. */
        DELETE a
        FROM [analytics].[unit_availability_daily] AS a
        INNER JOIN [ops].[unit] AS u ON u.[tenant_id] = a.[tenant_id] AND u.[unit_id] = a.[unit_id]
        INNER JOIN [ops].[property] AS p ON p.[tenant_id] = u.[tenant_id] AND p.[property_id] = u.[property_id]
        CROSS APPLY (SELECT CAST(CAST(@now_utc AS DATETIMEOFFSET(3)) AT TIME ZONE p.[time_zone] AS DATE) AS [local_today]) AS t
        WHERE a.[tenant_id] = @tenant_id
          AND (@property_id IS NULL OR u.[property_id] = @property_id)
          AND (u.[status_code] <> 'active' OR p.[status_code] <> 'active')
          AND a.[status_source] = 'derived'
          AND a.[availability_status_code] = 'available'
          AND a.[calendar_date] >= t.[local_today];

        /* 2. Unidades activas: calendario completo. */
        DECLARE @units [analytics].[id_list];
        INSERT INTO @units ([id])
        SELECT u.[unit_id]
        FROM [ops].[unit] AS u
        INNER JOIN [ops].[property] AS p ON p.[tenant_id] = u.[tenant_id] AND p.[property_id] = u.[property_id]
        WHERE u.[tenant_id] = @tenant_id
          AND (@property_id IS NULL OR u.[property_id] = @property_id)
          AND u.[status_code] = 'active' AND p.[status_code] = 'active';

        IF EXISTS (SELECT 1 FROM @units)
            EXEC [analytics].[usp_unit_availability_rebuild] @unit_ids = @units, @as_of_utc = @now_utc;

        /* 3. KPIs de todo el rango con datos. */
        DECLARE @from DATE, @to DATE;
        SELECT @from = MIN(x.[d]), @to = MAX(x.[d])
        FROM
        (
            SELECT MIN([calendar_date]) AS [d] FROM [analytics].[unit_availability_daily] WHERE [tenant_id] = @tenant_id
            UNION ALL SELECT MAX([calendar_date]) FROM [analytics].[unit_availability_daily] WHERE [tenant_id] = @tenant_id
            UNION ALL SELECT MIN([kpi_date]) FROM [analytics].[kpi_daily] WHERE [tenant_id] = @tenant_id
            UNION ALL SELECT MAX([kpi_date]) FROM [analytics].[kpi_daily] WHERE [tenant_id] = @tenant_id
        ) AS x;

        IF @from IS NOT NULL
            EXEC [analytics].[usp_kpi_refresh] @from_date = @from, @to_date = @to;

        UPDATE [ops].[recalc_request]
        SET [status_code] = 'done', [processed_at_utc] = SYSUTCDATETIME(), [error_message] = NULL
        WHERE [tenant_id] = @tenant_id AND [recalc_request_id] = @recalc_request_id;

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        DECLARE @message NVARCHAR(400) = LEFT(ERROR_MESSAGE(), 400);
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_recalc_request];

        -- Fuera de la transaccion deshecha: el pedido no vuelve a intentarse solo.
        IF @@TRANCOUNT = 0
            UPDATE [ops].[recalc_request]
            SET [status_code] = 'failed', [processed_at_utc] = SYSUTCDATETIME(), [error_message] = @message
            WHERE [tenant_id] = @tenant_id AND [recalc_request_id] = @recalc_request_id;

        RAISERROR (N'No se pudo atender el pedido de recálculo: %s', 16, 1, @message);
        RETURN;
    END CATCH;
END;
GO
