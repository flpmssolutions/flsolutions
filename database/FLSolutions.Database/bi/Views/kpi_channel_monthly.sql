CREATE VIEW [bi].[kpi_channel_monthly]
AS
SELECT
    k.[tenant_id], k.[property_id], k.[source_system_code], k.[kpi_month], k.[report_currency], k.[fx_rate_type_code],
    k.[reservations_count], k.[nights_sold], k.[lodging_revenue], k.[commission_amount], k.[has_estimated_amounts],
    k.[calc_version], k.[calculated_at_utc],
    s.[name] AS [channel_name]
FROM [analytics].[kpi_channel_monthly] AS k
INNER JOIN [ops].[source_system] AS s ON s.[source_system_code] = k.[source_system_code];
GO
