/*
  KPIs diarios por canal. Montos en la moneda de la propiedad y, como en bi.kpi_daily, convertidos a las
  dos monedas de reporte del cliente con la cotizacion oficial del dia de estadia (_1/_2) o de hoy (_today).
*/
CREATE VIEW [bi].[kpi_channel_daily]
AS
SELECT
    k.[tenant_id], k.[property_id], k.[source_system_code], k.[kpi_date], k.[report_currency], k.[fx_rate_type_code],
    k.[reservations_count], k.[nights_sold], k.[lodging_revenue], k.[commission_amount], k.[has_estimated_amounts],
    k.[calc_version], k.[calculated_at_utc],
    s.[name] AS [channel_name],
    t.[report_currency_1] AS [currency_1],
    t.[report_currency_2] AS [currency_2],
    CAST(k.[lodging_revenue]   * s1.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_1],
    CAST(k.[lodging_revenue]   * s2.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_2],
    CAST(k.[lodging_revenue]   * h1.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_1_today],
    CAST(k.[lodging_revenue]   * h2.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_2_today],
    CAST(k.[commission_amount] * s1.[factor] AS DECIMAL(19, 4)) AS [commission_amount_1],
    CAST(k.[commission_amount] * s2.[factor] AS DECIMAL(19, 4)) AS [commission_amount_2],
    CAST(k.[commission_amount] * h1.[factor] AS DECIMAL(19, 4)) AS [commission_amount_1_today],
    CAST(k.[commission_amount] * h2.[factor] AS DECIMAL(19, 4)) AS [commission_amount_2_today]
FROM [analytics].[kpi_channel_daily] AS k
INNER JOIN [ops].[source_system] AS s ON s.[source_system_code] = k.[source_system_code]
INNER JOIN [ops].[tenant] AS t ON t.[tenant_id] = k.[tenant_id]
INNER JOIN [ops].[property] AS p ON p.[tenant_id] = k.[tenant_id] AND p.[property_id] = k.[property_id]
CROSS APPLY (SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.[time_zone] AS DATE) AS [today]) AS d
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_1], 'official', k.[kpi_date]) AS s1
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_2], 'official', k.[kpi_date]) AS s2
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_1], 'official', d.[today]) AS h1
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_2], 'official', d.[today]) AS h2;
GO
