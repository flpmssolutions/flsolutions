/*
  Recalcula los KPIs del tenant de la sesion para un rango de fechas (spec kpi-calculation, design D7).

  - Reemplaza kpi_daily y kpi_channel_daily del rango, y kpi_monthly y kpi_channel_monthly de
    todos los meses que el rango toca (como suma de las filas diarias ya recalculadas).
  - Una fila diaria por propiedad y fecha con disponibilidad registrada o con actividad
    (noches, reservas creadas, canceladas o completadas).
  - Moneda de reporte = moneda de la propiedad; las noches en otra moneda usan la tasa guardada
    en la noche (sin tasa, no suman ingreso).
  - Idempotente.
*/
CREATE PROCEDURE [analytics].[usp_kpi_refresh]
    @from_date DATE,
    @to_date   DATE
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
    IF @from_date IS NULL OR @to_date IS NULL OR @from_date > @to_date
    BEGIN
        RAISERROR (N'Rango de fechas inválido para el cálculo de KPIs.', 16, 1);
        RETURN;
    END;

    DECLARE @calc_version VARCHAR(20) = '1';
    DECLARE @month_from DATE = DATEFROMPARTS(YEAR(@from_date), MONTH(@from_date), 1);
    DECLARE @month_to   DATE = DATEFROMPARTS(YEAR(@to_date), MONTH(@to_date), 1);

    /* ---------- Insumos del rango ---------- */
    CREATE TABLE #night
    (
        [property_id] INT NOT NULL, [source_system_code] VARCHAR(30) COLLATE DATABASE_DEFAULT NOT NULL, [kpi_date] DATE NOT NULL,
        [lodging] DECIMAL(19, 4) NULL, [discount] DECIMAL(19, 4) NULL, [tax] DECIMAL(19, 4) NULL, [commission] DECIMAL(19, 4) NULL,
        [is_estimated] BIT NOT NULL, [is_converted] BIT NOT NULL
    );
    INSERT INTO #night
    SELECT n.[property_id], r.[source_system_code], n.[stay_date],
           n.[lodging_amount] * k.[factor], n.[discount_amount] * k.[factor], n.[tax_amount] * k.[factor], n.[commission_amount] * k.[factor],
           n.[is_estimated], CASE WHEN n.[currency] <> p.[currency] THEN 1 ELSE 0 END
    FROM [analytics].[reservation_night] AS n
    INNER JOIN [analytics].[reservation] AS r ON r.[tenant_id] = n.[tenant_id] AND r.[reservation_id] = n.[reservation_id]
    INNER JOIN [ops].[property] AS p ON p.[tenant_id] = n.[tenant_id] AND p.[property_id] = n.[property_id]
    CROSS APPLY (SELECT CASE WHEN n.[currency] = p.[currency] THEN CAST(1 AS DECIMAL(19, 8)) ELSE n.[fx_rate_used] END AS [factor]) AS k
    WHERE n.[tenant_id] = @tenant_id AND n.[stay_date] BETWEEN @from_date AND @to_date;

    CREATE TABLE #created
    (
        [property_id] INT NOT NULL, [source_system_code] VARCHAR(30) COLLATE DATABASE_DEFAULT NOT NULL, [kpi_date] DATE NOT NULL, [lead_time_days] INT NULL
    );
    INSERT INTO #created
    SELECT r.[property_id], r.[source_system_code], b.[booked_date],
           CASE WHEN DATEDIFF(DAY, b.[booked_date], r.[check_in]) >= 0 THEN DATEDIFF(DAY, b.[booked_date], r.[check_in]) END
    FROM [analytics].[reservation] AS r
    CROSS APPLY (SELECT CAST(r.[booked_at_source] AS DATE) AS [booked_date]) AS b
    WHERE r.[tenant_id] = @tenant_id AND r.[booked_at_source] IS NOT NULL
      AND b.[booked_date] BETWEEN @from_date AND @to_date;

    CREATE TABLE #cancelled ([property_id] INT NOT NULL, [kpi_date] DATE NOT NULL, [reservation_id] INT NOT NULL);
    INSERT INTO #cancelled
    SELECT DISTINCT r.[property_id], c.[cancel_date], h.[reservation_id]
    FROM [analytics].[reservation_status_history] AS h
    INNER JOIN [analytics].[reservation] AS r ON r.[tenant_id] = h.[tenant_id] AND r.[reservation_id] = h.[reservation_id]
    INNER JOIN [ops].[property] AS p ON p.[tenant_id] = r.[tenant_id] AND p.[property_id] = r.[property_id]
    CROSS APPLY
    (
        SELECT COALESCE(CAST(h.[source_changed_at] AS DATE),
                        CAST(CAST(h.[recorded_at_utc] AS DATETIMEOFFSET(3)) AT TIME ZONE p.[time_zone] AS DATE)) AS [cancel_date]
    ) AS c
    WHERE h.[tenant_id] = @tenant_id AND h.[to_status_code] = 'cancelled'
      AND c.[cancel_date] BETWEEN @from_date AND @to_date;

    CREATE TABLE #completed ([property_id] INT NOT NULL, [kpi_date] DATE NOT NULL, [nights] INT NOT NULL);
    INSERT INTO #completed
    SELECT r.[property_id], r.[check_out], r.[nights]
    FROM [analytics].[reservation] AS r
    WHERE r.[tenant_id] = @tenant_id AND r.[effective_status_code] = 'completed'
      AND r.[check_out] BETWEEN @from_date AND @to_date;

    CREATE TABLE #avail
    (
        [property_id] INT NOT NULL, [kpi_date] DATE NOT NULL,
        [units] INT NOT NULL, [occupied] INT NOT NULL, [owner_block] INT NOT NULL, [maintenance_block] INT NOT NULL, [out_of_service] INT NOT NULL
    );
    INSERT INTO #avail
    SELECT a.[property_id], a.[calendar_date], COUNT(*),
           SUM(CASE WHEN a.[availability_status_code] = 'occupied' THEN 1 ELSE 0 END),
           SUM(CASE WHEN a.[availability_status_code] = 'owner_block' THEN 1 ELSE 0 END),
           SUM(CASE WHEN a.[availability_status_code] = 'maintenance_block' THEN 1 ELSE 0 END),
           SUM(CASE WHEN a.[availability_status_code] = 'out_of_service' THEN 1 ELSE 0 END)
    FROM [analytics].[unit_availability_daily] AS a
    WHERE a.[tenant_id] = @tenant_id AND a.[calendar_date] BETWEEN @from_date AND @to_date
    GROUP BY a.[property_id], a.[calendar_date];

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_kpi_refresh];

        /* ---------- Diario por propiedad ---------- */
        DELETE FROM [analytics].[kpi_daily] WHERE [tenant_id] = @tenant_id AND [kpi_date] BETWEEN @from_date AND @to_date;

        ;WITH [days] AS
        (
            SELECT [property_id], [kpi_date] FROM #avail
            UNION SELECT [property_id], [kpi_date] FROM #night
            UNION SELECT [property_id], [kpi_date] FROM #created
            UNION SELECT [property_id], [kpi_date] FROM #cancelled
            UNION SELECT [property_id], [kpi_date] FROM #completed
        )
        INSERT INTO [analytics].[kpi_daily]
            ([tenant_id], [property_id], [kpi_date], [report_currency], [fx_rate_type_code],
             [nights_available], [nights_occupied], [nights_owner_block], [nights_maintenance_block], [nights_out_of_service],
             [lodging_revenue], [discount_amount], [tax_amount], [commission_amount], [has_estimated_amounts],
             [reservations_created], [reservations_cancelled], [completed_stays], [completed_stay_nights],
             [lead_time_days_sum], [lead_time_reservations], [calc_version])
        SELECT
            @tenant_id, d.[property_id], d.[kpi_date], p.[currency],
            CASE WHEN rv.[converted] = 1 THEN 'official' END,
            COALESCE(av.[units] - av.[out_of_service] - CASE WHEN p.[exclude_owner_block_from_availability] = 1 THEN av.[owner_block] ELSE 0 END, 0),
            COALESCE(av.[occupied], 0), COALESCE(av.[owner_block], 0), COALESCE(av.[maintenance_block], 0), COALESCE(av.[out_of_service], 0),
            COALESCE(rv.[lodging], 0), COALESCE(rv.[discount], 0), COALESCE(rv.[tax], 0), COALESCE(rv.[commission], 0),
            COALESCE(rv.[estimated], 0),
            COALESCE(cr.[created], 0), COALESCE(ca.[cancelled], 0), COALESCE(co.[stays], 0), COALESCE(co.[nights], 0),
            COALESCE(cr.[lead_sum], 0), COALESCE(cr.[lead_n], 0),
            @calc_version
        FROM [days] AS d
        INNER JOIN [ops].[property] AS p ON p.[tenant_id] = @tenant_id AND p.[property_id] = d.[property_id]
        LEFT JOIN #avail AS av ON av.[property_id] = d.[property_id] AND av.[kpi_date] = d.[kpi_date]
        LEFT JOIN
        (
            SELECT [property_id], [kpi_date], SUM([lodging]) AS [lodging], SUM([discount]) AS [discount], SUM([tax]) AS [tax], SUM([commission]) AS [commission],
                   MAX(CAST([is_estimated] AS INT)) AS [estimated], MAX(CAST([is_converted] AS INT)) AS [converted]
            FROM #night GROUP BY [property_id], [kpi_date]
        ) AS rv ON rv.[property_id] = d.[property_id] AND rv.[kpi_date] = d.[kpi_date]
        LEFT JOIN
        (
            SELECT [property_id], [kpi_date], COUNT(*) AS [created], SUM(CAST([lead_time_days] AS BIGINT)) AS [lead_sum], COUNT([lead_time_days]) AS [lead_n]
            FROM #created GROUP BY [property_id], [kpi_date]
        ) AS cr ON cr.[property_id] = d.[property_id] AND cr.[kpi_date] = d.[kpi_date]
        LEFT JOIN
        (
            SELECT [property_id], [kpi_date], COUNT(DISTINCT [reservation_id]) AS [cancelled] FROM #cancelled GROUP BY [property_id], [kpi_date]
        ) AS ca ON ca.[property_id] = d.[property_id] AND ca.[kpi_date] = d.[kpi_date]
        LEFT JOIN
        (
            SELECT [property_id], [kpi_date], COUNT(*) AS [stays], SUM([nights]) AS [nights] FROM #completed GROUP BY [property_id], [kpi_date]
        ) AS co ON co.[property_id] = d.[property_id] AND co.[kpi_date] = d.[kpi_date];

        /* ---------- Diario por canal ---------- */
        DELETE FROM [analytics].[kpi_channel_daily] WHERE [tenant_id] = @tenant_id AND [kpi_date] BETWEEN @from_date AND @to_date;

        ;WITH [days] AS
        (
            SELECT [property_id], [source_system_code], [kpi_date] FROM #night
            UNION SELECT [property_id], [source_system_code], [kpi_date] FROM #created
        )
        INSERT INTO [analytics].[kpi_channel_daily]
            ([tenant_id], [property_id], [source_system_code], [kpi_date], [report_currency], [fx_rate_type_code],
             [reservations_count], [nights_sold], [lodging_revenue], [commission_amount], [has_estimated_amounts], [calc_version])
        SELECT
            @tenant_id, d.[property_id], d.[source_system_code], d.[kpi_date], p.[currency],
            CASE WHEN rv.[converted] = 1 THEN 'official' END,
            COALESCE(cr.[created], 0), COALESCE(rv.[nights], 0), COALESCE(rv.[lodging], 0), COALESCE(rv.[commission], 0),
            COALESCE(rv.[estimated], 0), @calc_version
        FROM [days] AS d
        INNER JOIN [ops].[property] AS p ON p.[tenant_id] = @tenant_id AND p.[property_id] = d.[property_id]
        LEFT JOIN
        (
            SELECT [property_id], [source_system_code], [kpi_date], COUNT(*) AS [nights], SUM([lodging]) AS [lodging], SUM([commission]) AS [commission],
                   MAX(CAST([is_estimated] AS INT)) AS [estimated], MAX(CAST([is_converted] AS INT)) AS [converted]
            FROM #night GROUP BY [property_id], [source_system_code], [kpi_date]
        ) AS rv ON rv.[property_id] = d.[property_id] AND rv.[source_system_code] = d.[source_system_code] AND rv.[kpi_date] = d.[kpi_date]
        LEFT JOIN
        (
            SELECT [property_id], [source_system_code], [kpi_date], COUNT(*) AS [created] FROM #created GROUP BY [property_id], [source_system_code], [kpi_date]
        ) AS cr ON cr.[property_id] = d.[property_id] AND cr.[source_system_code] = d.[source_system_code] AND cr.[kpi_date] = d.[kpi_date];

        /* ---------- Mensual: suma de los diarios de los meses tocados ---------- */
        DELETE FROM [analytics].[kpi_monthly] WHERE [tenant_id] = @tenant_id AND [kpi_month] BETWEEN @month_from AND @month_to;

        INSERT INTO [analytics].[kpi_monthly]
            ([tenant_id], [property_id], [kpi_month], [report_currency], [fx_rate_type_code],
             [nights_available], [nights_occupied], [nights_owner_block], [nights_maintenance_block], [nights_out_of_service],
             [lodging_revenue], [discount_amount], [tax_amount], [commission_amount], [has_estimated_amounts],
             [reservations_created], [reservations_cancelled], [completed_stays], [completed_stay_nights],
             [lead_time_days_sum], [lead_time_reservations], [calc_version])
        SELECT
            @tenant_id, k.[property_id], m.[kpi_month], MAX(k.[report_currency]), MAX(k.[fx_rate_type_code]),
            SUM(k.[nights_available]), SUM(k.[nights_occupied]), SUM(k.[nights_owner_block]), SUM(k.[nights_maintenance_block]), SUM(k.[nights_out_of_service]),
            SUM(k.[lodging_revenue]), SUM(k.[discount_amount]), SUM(k.[tax_amount]), SUM(k.[commission_amount]), MAX(CAST(k.[has_estimated_amounts] AS INT)),
            SUM(k.[reservations_created]), SUM(k.[reservations_cancelled]), SUM(k.[completed_stays]), SUM(k.[completed_stay_nights]),
            SUM(k.[lead_time_days_sum]), SUM(k.[lead_time_reservations]),
            @calc_version
        FROM [analytics].[kpi_daily] AS k
        CROSS APPLY (SELECT DATEFROMPARTS(YEAR(k.[kpi_date]), MONTH(k.[kpi_date]), 1) AS [kpi_month]) AS m
        WHERE k.[tenant_id] = @tenant_id AND k.[kpi_date] BETWEEN @month_from AND EOMONTH(@month_to)
        GROUP BY k.[property_id], m.[kpi_month];

        DELETE FROM [analytics].[kpi_channel_monthly] WHERE [tenant_id] = @tenant_id AND [kpi_month] BETWEEN @month_from AND @month_to;

        INSERT INTO [analytics].[kpi_channel_monthly]
            ([tenant_id], [property_id], [source_system_code], [kpi_month], [report_currency], [fx_rate_type_code],
             [reservations_count], [nights_sold], [lodging_revenue], [commission_amount], [has_estimated_amounts], [calc_version])
        SELECT
            @tenant_id, k.[property_id], k.[source_system_code], m.[kpi_month], MAX(k.[report_currency]), MAX(k.[fx_rate_type_code]),
            SUM(k.[reservations_count]), SUM(k.[nights_sold]), SUM(k.[lodging_revenue]), SUM(k.[commission_amount]),
            MAX(CAST(k.[has_estimated_amounts] AS INT)), @calc_version
        FROM [analytics].[kpi_channel_daily] AS k
        CROSS APPLY (SELECT DATEFROMPARTS(YEAR(k.[kpi_date]), MONTH(k.[kpi_date]), 1) AS [kpi_month]) AS m
        WHERE k.[tenant_id] = @tenant_id AND k.[kpi_date] BETWEEN @month_from AND EOMONTH(@month_to)
        GROUP BY k.[property_id], k.[source_system_code], m.[kpi_month];

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_kpi_refresh];
        THROW;
    END CATCH;
END;
GO
