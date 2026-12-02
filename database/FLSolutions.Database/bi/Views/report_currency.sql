/*
  Monedas de reporte de cada cliente, una fila por moneda: 1 = "Moneda 1" (por defecto), 2 = "Moneda 2".
  Alimenta el filtro "Moneda" de Power BI; las vistas bi.kpi_daily, bi.kpi_channel_daily y
  bi.reservation_monthly traen los montos ya convertidos (columnas _1 y _2).
  currency_sort: orden del filtro, igual para un mismo codigo en todos los clientes (el modelo de Power BI
  es unico y "ordenar por columna" exige un solo valor de orden por codigo).
*/
CREATE VIEW [bi].[report_currency]
AS
WITH [c] AS
(
    SELECT t.[tenant_id], CAST(1 AS TINYINT) AS [currency_slot], t.[report_currency_1] AS [currency_code] FROM [ops].[tenant] AS t
    UNION ALL
    SELECT t.[tenant_id], CAST(2 AS TINYINT), t.[report_currency_2] FROM [ops].[tenant] AS t
)
SELECT
    c.[tenant_id],
    c.[currency_slot],
    c.[currency_code],
    CAST(MIN(c.[currency_slot]) OVER (PARTITION BY c.[currency_code]) AS TINYINT) AS [currency_sort]
FROM [c];
GO
