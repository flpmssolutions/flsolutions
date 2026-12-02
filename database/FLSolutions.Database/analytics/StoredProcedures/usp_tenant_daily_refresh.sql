/*
  Pasada diaria de un tenant (portal-uploads, D8). La ejecuta el proceso en segundo plano una vez por
  dia para cada tenant activo:
    1. Estado efectivo de las reservas por fecha (usp_reservation_refresh_effective_status).
    2. Calendario de las unidades activas de propiedades activas, que asi llega a 12 meses despues de hoy.
    3. KPIs de todo el rango con calendario o KPIs del tenant.
  Idempotente: una segunda ejecucion con la misma fecha no cambia nada.

  Tenant = SESSION_CONTEXT('tenant_id'). Solo lo ejecuta app_job.
  @as_of_utc: momento de referencia para "hoy" (por defecto, ahora). Permite tests con fecha fija.
*/
CREATE PROCEDURE [analytics].[usp_tenant_daily_refresh]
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

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_tenant_daily_refresh];

        /* 1. Estados por fecha. */
        EXEC [analytics].[usp_reservation_refresh_effective_status] @as_of_utc = @now_utc;

        /* 2. Calendario de las unidades que se alquilan. */
        DECLARE @units [analytics].[id_list];
        INSERT INTO @units ([id])
        SELECT u.[unit_id]
        FROM [ops].[unit] AS u
        INNER JOIN [ops].[property] AS p ON p.[tenant_id] = u.[tenant_id] AND p.[property_id] = u.[property_id]
        WHERE u.[tenant_id] = @tenant_id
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

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        DECLARE @message NVARCHAR(400) = LEFT(ERROR_MESSAGE(), 400);
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_tenant_daily_refresh];

        RAISERROR (N'No se pudo hacer la pasada diaria: %s', 16, 1, @message);
        RETURN;
    END CATCH;
END;
GO
