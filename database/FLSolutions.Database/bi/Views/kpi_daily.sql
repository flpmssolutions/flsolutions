/*
  KPIs diarios para Power BI. Los montos originales estan en la moneda de la propiedad (report_currency).
  Ademas trae cada monto convertido a las dos monedas de reporte del cliente (ops.tenant.report_currency_1/2)
  con la cotizacion oficial:
    - sufijo _1 / _2:             cotizacion vigente el dia de la estadia (kpi_date). Es la vista por defecto.
    - sufijo _1_today / _2_today: cotizacion vigente hoy (fecha local de la propiedad), "moneda constante".
  NULL si no hay cotizacion aplicable.
*/
CREATE VIEW [bi].[kpi_daily]
AS
SELECT
    k.[tenant_id], k.[property_id], k.[kpi_date], k.[report_currency], k.[fx_rate_type_code],
    k.[nights_available], k.[nights_occupied], k.[nights_owner_block], k.[nights_maintenance_block], k.[nights_out_of_service],
    k.[lodging_revenue], k.[discount_amount], k.[tax_amount], k.[commission_amount], k.[has_estimated_amounts],
    k.[reservations_created], k.[reservations_cancelled], k.[completed_stays], k.[completed_stay_nights],
    k.[lead_time_days_sum], k.[lead_time_reservations], k.[calc_version], k.[calculated_at_utc],
    t.[report_currency_1] AS [currency_1],
    t.[report_currency_2] AS [currency_2],
    CAST(k.[lodging_revenue]   * s1.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_1],
    CAST(k.[lodging_revenue]   * s2.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_2],
    CAST(k.[lodging_revenue]   * h1.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_1_today],
    CAST(k.[lodging_revenue]   * h2.[factor] AS DECIMAL(19, 4)) AS [lodging_revenue_2_today],
    CAST(k.[discount_amount]   * s1.[factor] AS DECIMAL(19, 4)) AS [discount_amount_1],
    CAST(k.[discount_amount]   * s2.[factor] AS DECIMAL(19, 4)) AS [discount_amount_2],
    CAST(k.[discount_amount]   * h1.[factor] AS DECIMAL(19, 4)) AS [discount_amount_1_today],
    CAST(k.[discount_amount]   * h2.[factor] AS DECIMAL(19, 4)) AS [discount_amount_2_today],
    CAST(k.[tax_amount]        * s1.[factor] AS DECIMAL(19, 4)) AS [tax_amount_1],
    CAST(k.[tax_amount]        * s2.[factor] AS DECIMAL(19, 4)) AS [tax_amount_2],
    CAST(k.[tax_amount]        * h1.[factor] AS DECIMAL(19, 4)) AS [tax_amount_1_today],
    CAST(k.[tax_amount]        * h2.[factor] AS DECIMAL(19, 4)) AS [tax_amount_2_today],
    CAST(k.[commission_amount] * s1.[factor] AS DECIMAL(19, 4)) AS [commission_amount_1],
    CAST(k.[commission_amount] * s2.[factor] AS DECIMAL(19, 4)) AS [commission_amount_2],
    CAST(k.[commission_amount] * h1.[factor] AS DECIMAL(19, 4)) AS [commission_amount_1_today],
    CAST(k.[commission_amount] * h2.[factor] AS DECIMAL(19, 4)) AS [commission_amount_2_today]
FROM [analytics].[kpi_daily] AS k
INNER JOIN [ops].[tenant] AS t ON t.[tenant_id] = k.[tenant_id]
INNER JOIN [ops].[property] AS p ON p.[tenant_id] = k.[tenant_id] AND p.[property_id] = k.[property_id]
CROSS APPLY (SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.[time_zone] AS DATE) AS [today]) AS d
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_1], 'official', k.[kpi_date]) AS s1
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_2], 'official', k.[kpi_date]) AS s2
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_1], 'official', d.[today]) AS h1
CROSS APPLY [analytics].[fn_fx_factor](k.[report_currency], t.[report_currency_2], 'official', d.[today]) AS h2;
GO
