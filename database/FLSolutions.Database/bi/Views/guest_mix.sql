/*
  Mezcla de huespedes agregada por tenant x propiedad x periodo (spec guest-data-privacy).
  Dos niveles de periodo: 'month' (period_start = primer dia del mes) y 'year' (1 de enero).
  En cada nivel: un grupo con al menos el umbral de reservas se publica con su nombre; los grupos
  por debajo del umbral se suman en 'other' ("Otros"), que tambien se omite si no llega al umbral.
  Umbral: ops.platform_setting 'guest_min_group_size' (5 si falta o es invalido).
  Excluye reservas canceladas y no-show. Nunca expone filas individuales.
*/
CREATE VIEW [bi].[guest_mix]
AS
WITH [threshold] AS
(
    SELECT COALESCE(MAX(TRY_CAST(ps.[setting_value] AS INT)), 5) AS [min_group_size]
    FROM [ops].[platform_setting] AS ps
    WHERE ps.[setting_key] = 'guest_min_group_size'
),
[grouped] AS
(
    SELECT r.[tenant_id], r.[property_id], p.[period_type], p.[period_start], d.[dimension], d.[dimension_value],
           COUNT(*) AS [reservations_count]
    FROM [analytics].[guest_profile] AS g
    INNER JOIN [analytics].[reservation] AS r
        ON r.[tenant_id] = g.[tenant_id]
       AND r.[reservation_id] = g.[reservation_id]
    CROSS APPLY (VALUES
        (CAST('month' AS VARCHAR(10)), DATEFROMPARTS(YEAR(r.[check_in]), MONTH(r.[check_in]), 1)),
        (CAST('year' AS VARCHAR(10)),  DATEFROMPARTS(YEAR(r.[check_in]), 1, 1))
    ) AS p ([period_type], [period_start])
    CROSS APPLY (VALUES
        (CAST('country' AS VARCHAR(20)),  CAST(g.[country_code] AS VARCHAR(10))),
        (CAST('age_band' AS VARCHAR(20)), CAST(g.[age_band_code] AS VARCHAR(10)))
    ) AS d ([dimension], [dimension_value])
    WHERE r.[effective_status_code] <> 'cancelled'
      AND r.[effective_status_code] <> 'no_show'
      AND d.[dimension_value] IS NOT NULL
    GROUP BY r.[tenant_id], r.[property_id], p.[period_type], p.[period_start], d.[dimension], d.[dimension_value]
),
[visible] AS
(
    SELECT g.[tenant_id], g.[property_id], g.[period_type], g.[period_start], g.[dimension], g.[dimension_value],
           g.[reservations_count]
    FROM [grouped] AS g
    CROSS JOIN [threshold] AS t
    WHERE g.[reservations_count] >= t.[min_group_size]
    UNION ALL
    SELECT g.[tenant_id], g.[property_id], g.[period_type], g.[period_start], g.[dimension], CAST('other' AS VARCHAR(10)),
           SUM(g.[reservations_count])
    FROM [grouped] AS g
    CROSS JOIN [threshold] AS t
    WHERE g.[reservations_count] < t.[min_group_size]
    GROUP BY g.[tenant_id], g.[property_id], g.[period_type], g.[period_start], g.[dimension], t.[min_group_size]
    HAVING SUM(g.[reservations_count]) >= t.[min_group_size]
)
SELECT
    v.[tenant_id],
    v.[property_id],
    v.[period_type],
    v.[period_start],
    v.[dimension],
    v.[dimension_value],
    CAST(CASE
             WHEN v.[dimension_value] = 'other' THEN N'Otros'
             WHEN v.[dimension] = 'country' THEN COALESCE(c.[name], CAST(v.[dimension_value] AS NVARCHAR(100)))
             ELSE COALESCE(ab.[name], CAST(v.[dimension_value] AS NVARCHAR(100)))
         END AS NVARCHAR(100)) AS [dimension_label],
    CAST(CASE WHEN v.[dimension_value] = 'other' THEN 999 WHEN v.[dimension] = 'age_band' THEN COALESCE(ab.[sort_order], 900) ELSE 1 END AS INT) AS [sort_order],
    v.[reservations_count]
FROM [visible] AS v
LEFT JOIN [analytics].[country] AS c
    ON v.[dimension] = 'country' AND c.[country_code] = v.[dimension_value]
LEFT JOIN [analytics].[age_band] AS ab
    ON v.[dimension] = 'age_band' AND ab.[age_band_code] = v.[dimension_value];
GO
