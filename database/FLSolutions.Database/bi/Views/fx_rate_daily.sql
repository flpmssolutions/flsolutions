CREATE VIEW [bi].[fx_rate_daily]
AS
SELECT
    f.[from_currency], f.[to_currency], f.[rate_type_code], f.[effective_date], f.[rate], f.[source], f.[quality_status]
FROM [analytics].[fx_rate_daily] AS f;
GO
