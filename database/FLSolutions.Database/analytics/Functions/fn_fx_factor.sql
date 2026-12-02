/*
  Factor para convertir un monto de @from_currency a @to_currency con la cotizacion @rate_type_code
  vigente en @on_date: la ultima publicada en esa fecha o antes, sin las marcadas 'suspect' (mismo
  criterio que usp_reservation_rebuild_nights). Usa la cotizacion directa o la inversa.
  Devuelve 1 si las monedas son iguales y NULL si no hay cotizacion aplicable.
*/
CREATE FUNCTION [analytics].[fn_fx_factor]
(
    @from_currency  CHAR(3),
    @to_currency    CHAR(3),
    @rate_type_code VARCHAR(20),
    @on_date        DATE
)
RETURNS TABLE
AS
RETURN
SELECT CAST(CASE WHEN @from_currency = @to_currency THEN 1 ELSE q.[factor] END AS DECIMAL(28, 14)) AS [factor]
FROM (SELECT 1 AS [one]) AS o
OUTER APPLY
(
    SELECT TOP (1) x.[factor]
    FROM
    (
        SELECT CAST(f.[rate] AS DECIMAL(28, 14)) AS [factor], f.[effective_date]
        FROM [analytics].[fx_rate_daily] AS f
        WHERE f.[from_currency] = @from_currency AND f.[to_currency] = @to_currency
          AND f.[rate_type_code] = @rate_type_code AND f.[quality_status] <> 'suspect'
          AND f.[effective_date] <= @on_date
        UNION ALL
        SELECT CAST(CAST(1 AS DECIMAL(38, 20)) / f.[rate] AS DECIMAL(28, 14)), f.[effective_date]
        FROM [analytics].[fx_rate_daily] AS f
        WHERE f.[from_currency] = @to_currency AND f.[to_currency] = @from_currency
          AND f.[rate_type_code] = @rate_type_code AND f.[quality_status] <> 'suspect'
          AND f.[effective_date] <= @on_date
    ) AS x
    WHERE @from_currency <> @to_currency
    ORDER BY x.[effective_date] DESC
) AS q;
GO
