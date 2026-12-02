/*
  Reservas agregadas para Power BI (spec bi-reservation-views): tenant x propiedad x canal x mes de
  check-in x resultado x banda de duracion x banda de anticipacion. Sin datos de huespedes.
  Ingreso y comision: suma de las noches convertidas a la moneda de la propiedad (como los KPIs).
  Canceladas y no-show no tienen noches: figuran con su cantidad y 0 noches / 0 ingreso.
  Ingreso y comision tambien en las dos monedas de reporte del cliente (ops.tenant.report_currency_1/2),
  con la cotizacion oficial de cada noche (_1/_2) o la de hoy (_1_today/_2_today), como bi.kpi_daily.
*/
CREATE VIEW [bi].[reservation_monthly]
AS
WITH [res] AS
(
    SELECT
        r.[tenant_id], r.[property_id], r.[source_system_code],
        DATEFROMPARTS(YEAR(r.[check_in]), MONTH(r.[check_in]), 1) AS [check_in_month],
        CASE r.[effective_status_code] WHEN 'cancelled' THEN 'cancelled' WHEN 'no_show' THEN 'no_show' ELSE 'stay' END AS [stay_outcome],
        r.[nights],
        CASE WHEN r.[booked_at_source] IS NULL THEN NULL
             ELSE DATEDIFF(DAY, CAST(r.[booked_at_source] AS DATE), r.[check_in]) END AS [lead_days],
        COALESCE(n.[nights_count], 0) AS [stay_nights],
        COALESCE(n.[lodging], 0) AS [lodging_revenue],
        COALESCE(n.[commission], 0) AS [commission_amount],
        t.[report_currency_1] AS [currency_1],
        t.[report_currency_2] AS [currency_2],
        IIF(n.[nights_count] = 0, 0, n.[lodging_1]) AS [lodging_revenue_1],
        IIF(n.[nights_count] = 0, 0, n.[lodging_2]) AS [lodging_revenue_2],
        COALESCE(n.[lodging], 0) * h1.[factor] AS [lodging_revenue_1_today],
        COALESCE(n.[lodging], 0) * h2.[factor] AS [lodging_revenue_2_today],
        IIF(n.[nights_count] = 0, 0, n.[commission_1]) AS [commission_amount_1],
        IIF(n.[nights_count] = 0, 0, n.[commission_2]) AS [commission_amount_2],
        COALESCE(n.[commission], 0) * h1.[factor] AS [commission_amount_1_today],
        COALESCE(n.[commission], 0) * h2.[factor] AS [commission_amount_2_today]
    FROM [analytics].[reservation] AS r
    INNER JOIN [ops].[tenant] AS t ON t.[tenant_id] = r.[tenant_id]
    INNER JOIN [ops].[property] AS p ON p.[tenant_id] = r.[tenant_id] AND p.[property_id] = r.[property_id]
    CROSS APPLY (SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.[time_zone] AS DATE) AS [today]) AS d
    CROSS APPLY [analytics].[fn_fx_factor](p.[currency], t.[report_currency_1], 'official', d.[today]) AS h1
    CROSS APPLY [analytics].[fn_fx_factor](p.[currency], t.[report_currency_2], 'official', d.[today]) AS h2
    OUTER APPLY
    (
        SELECT COUNT(*) AS [nights_count],
               SUM(x.[lodging_amount] * f.[factor]) AS [lodging],
               SUM(x.[commission_amount] * f.[factor]) AS [commission],
               SUM(x.[lodging_amount] * f.[factor] * s1.[factor]) AS [lodging_1],
               SUM(x.[lodging_amount] * f.[factor] * s2.[factor]) AS [lodging_2],
               SUM(x.[commission_amount] * f.[factor] * s1.[factor]) AS [commission_1],
               SUM(x.[commission_amount] * f.[factor] * s2.[factor]) AS [commission_2]
        FROM [analytics].[reservation_night] AS x
        CROSS APPLY (SELECT CASE WHEN x.[currency] = p.[currency] THEN CAST(1 AS DECIMAL(19, 8)) ELSE x.[fx_rate_used] END AS [factor]) AS f
        CROSS APPLY [analytics].[fn_fx_factor](p.[currency], t.[report_currency_1], 'official', x.[stay_date]) AS s1
        CROSS APPLY [analytics].[fn_fx_factor](p.[currency], t.[report_currency_2], 'official', x.[stay_date]) AS s2
        WHERE x.[tenant_id] = r.[tenant_id] AND x.[reservation_id] = r.[reservation_id]
    ) AS n
),
[banded] AS
(
    SELECT res.*,
           CASE WHEN res.[nights] <= 2 THEN 1 WHEN res.[nights] <= 4 THEN 2 WHEN res.[nights] <= 7 THEN 3 WHEN res.[nights] <= 14 THEN 4 ELSE 5 END AS [stay_length_order],
           CASE WHEN res.[lead_days] IS NULL OR res.[lead_days] < 0 THEN 6
                WHEN res.[lead_days] <= 7 THEN 1 WHEN res.[lead_days] <= 30 THEN 2 WHEN res.[lead_days] <= 60 THEN 3
                WHEN res.[lead_days] <= 90 THEN 4 ELSE 5 END AS [lead_time_order]
    FROM [res]
)
SELECT
    b.[tenant_id],
    b.[property_id],
    b.[source_system_code],
    s.[name] AS [channel_name],
    b.[check_in_month],
    CAST(b.[stay_outcome] AS VARCHAR(10)) AS [stay_outcome],
    CAST(CASE b.[stay_outcome] WHEN 'stay' THEN N'Estadía' WHEN 'cancelled' THEN N'Cancelada' ELSE N'No-show' END AS NVARCHAR(20)) AS [stay_outcome_label],
    b.[stay_length_order],
    CAST(CHOOSE(b.[stay_length_order], N'1-2 noches', N'3-4 noches', N'5-7 noches', N'8-14 noches', N'15+ noches') AS NVARCHAR(20)) AS [stay_length_band],
    b.[lead_time_order],
    CAST(CHOOSE(b.[lead_time_order], N'0-7 días', N'8-30 días', N'31-60 días', N'61-90 días', N'Más de 90 días', N'Sin dato') AS NVARCHAR(20)) AS [lead_time_band],
    COUNT(*) AS [reservations],
    SUM(b.[stay_nights]) AS [nights],
    CAST(SUM(b.[lodging_revenue]) AS DECIMAL(19, 4)) AS [lodging_revenue],
    CAST(SUM(b.[commission_amount]) AS DECIMAL(19, 4)) AS [commission_amount],
    b.[currency_1],
    b.[currency_2],
    CAST(SUM(b.[lodging_revenue_1]) AS DECIMAL(19, 4)) AS [lodging_revenue_1],
    CAST(SUM(b.[lodging_revenue_2]) AS DECIMAL(19, 4)) AS [lodging_revenue_2],
    CAST(SUM(b.[lodging_revenue_1_today]) AS DECIMAL(19, 4)) AS [lodging_revenue_1_today],
    CAST(SUM(b.[lodging_revenue_2_today]) AS DECIMAL(19, 4)) AS [lodging_revenue_2_today],
    CAST(SUM(b.[commission_amount_1]) AS DECIMAL(19, 4)) AS [commission_amount_1],
    CAST(SUM(b.[commission_amount_2]) AS DECIMAL(19, 4)) AS [commission_amount_2],
    CAST(SUM(b.[commission_amount_1_today]) AS DECIMAL(19, 4)) AS [commission_amount_1_today],
    CAST(SUM(b.[commission_amount_2_today]) AS DECIMAL(19, 4)) AS [commission_amount_2_today]
FROM [banded] AS b
INNER JOIN [ops].[source_system] AS s ON s.[source_system_code] = b.[source_system_code]
GROUP BY b.[tenant_id], b.[property_id], b.[source_system_code], s.[name], b.[check_in_month], b.[stay_outcome],
         b.[stay_length_order], b.[lead_time_order], b.[currency_1], b.[currency_2];
GO
