/*
  Regenera las noches de un conjunto de reservas del tenant de la sesion (design D5, D8).

  - Borra todas las noches de esas reservas y las vuelve a generar desde los totales de la reserva.
  - Canceladas y no-show (estado efectivo) quedan sin noches: no ocupan ni generan ingreso.
  - Cada monto total se reparte en partes iguales: ROUND(total / noches, 2) y la diferencia de
    redondeo en la ultima noche, para que la suma sea exacta. Si la fuente no informo precio por
    noche, las noches se marcan estimadas con metodo 'uniform'.
  - Alojamiento faltante: total_amount - tax_amount.
  - Moneda distinta de la de la propiedad: guarda la cotizacion oficial vigente en la fecha de
    estadia (directa o inversa). Sin cotizacion, la noche queda sin convertir.
*/
CREATE PROCEDURE [analytics].[usp_reservation_rebuild_nights]
    @reservation_ids [analytics].[id_list] READONLY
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

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_rebuild_nights];

        DELETE n
        FROM [analytics].[reservation_night] AS n
        INNER JOIN @reservation_ids AS i ON i.[id] = n.[reservation_id]
        WHERE n.[tenant_id] = @tenant_id;

        ;WITH [digits] AS
        (
            SELECT [d] FROM (VALUES (0), (1), (2), (3), (4), (5), (6), (7), (8), (9)) AS v ([d])
        ),
        [numbers] AS
        (
            SELECT a.[d] + b.[d] * 10 + c.[d] * 100 AS [n]
            FROM [digits] AS a CROSS JOIN [digits] AS b CROSS JOIN [digits] AS c
        ),
        [res] AS
        (
            SELECT r.[tenant_id], r.[reservation_id], r.[property_id], r.[unit_id], r.[check_in], r.[nights],
                   r.[currency], p.[currency] AS [property_currency], r.[nightly_amounts_provided],
                   COALESCE(r.[lodging_amount], r.[total_amount] - COALESCE(r.[tax_amount], 0), 0) AS [lodging_total],
                   COALESCE(r.[discount_amount], 0)   AS [discount_total],
                   COALESCE(r.[tax_amount], 0)        AS [tax_total],
                   COALESCE(r.[commission_amount], 0) AS [commission_total]
            FROM [analytics].[reservation] AS r
            INNER JOIN @reservation_ids AS i ON i.[id] = r.[reservation_id]
            INNER JOIN [ops].[property] AS p ON p.[tenant_id] = r.[tenant_id] AND p.[property_id] = r.[property_id]
            WHERE r.[tenant_id] = @tenant_id
              AND r.[effective_status_code] <> 'cancelled'
              AND r.[effective_status_code] <> 'no_show'
        )
        INSERT INTO [analytics].[reservation_night]
            ([tenant_id], [reservation_id], [property_id], [unit_id], [stay_date], [currency],
             [lodging_amount], [discount_amount], [tax_amount], [commission_amount],
             [is_estimated], [allocation_method],
             [report_currency], [fx_rate_type_code], [fx_rate_used], [fx_rate_date])
        SELECT
            r.[tenant_id], r.[reservation_id], r.[property_id], r.[unit_id], x.[stay_date], r.[currency],
            CASE WHEN x.[is_last] = 1 THEN r.[lodging_total]    - ROUND(r.[lodging_total]    / r.[nights], 2) * (r.[nights] - 1) ELSE ROUND(r.[lodging_total]    / r.[nights], 2) END,
            CASE WHEN x.[is_last] = 1 THEN r.[discount_total]   - ROUND(r.[discount_total]   / r.[nights], 2) * (r.[nights] - 1) ELSE ROUND(r.[discount_total]   / r.[nights], 2) END,
            CASE WHEN x.[is_last] = 1 THEN r.[tax_total]        - ROUND(r.[tax_total]        / r.[nights], 2) * (r.[nights] - 1) ELSE ROUND(r.[tax_total]        / r.[nights], 2) END,
            CASE WHEN x.[is_last] = 1 THEN r.[commission_total] - ROUND(r.[commission_total] / r.[nights], 2) * (r.[nights] - 1) ELSE ROUND(r.[commission_total] / r.[nights], 2) END,
            CASE WHEN r.[nightly_amounts_provided] = 1 THEN 0 ELSE 1 END,
            CASE WHEN r.[nightly_amounts_provided] = 1 THEN NULL ELSE 'uniform' END,
            CASE WHEN fx.[rate] IS NOT NULL THEN r.[property_currency] END,
            CASE WHEN fx.[rate] IS NOT NULL THEN 'official' END,
            fx.[rate],
            fx.[effective_date]
        FROM [res] AS r
        INNER JOIN [numbers] AS nb ON nb.[n] < r.[nights]
        CROSS APPLY
        (
            SELECT DATEADD(DAY, nb.[n], r.[check_in]) AS [stay_date],
                   CASE WHEN nb.[n] = r.[nights] - 1 THEN 1 ELSE 0 END AS [is_last]
        ) AS x
        OUTER APPLY
        (
            SELECT TOP (1) CAST(q.[rate] AS DECIMAL(19, 8)) AS [rate], q.[effective_date]
            FROM
            (
                SELECT f.[rate], f.[effective_date]
                FROM [analytics].[fx_rate_daily] AS f
                WHERE f.[from_currency] = r.[currency] AND f.[to_currency] = r.[property_currency]
                  AND f.[rate_type_code] = 'official' AND f.[quality_status] <> 'suspect'
                  AND f.[effective_date] <= x.[stay_date]
                UNION ALL
                SELECT 1.0 / f.[rate], f.[effective_date]
                FROM [analytics].[fx_rate_daily] AS f
                WHERE f.[from_currency] = r.[property_currency] AND f.[to_currency] = r.[currency]
                  AND f.[rate_type_code] = 'official' AND f.[quality_status] <> 'suspect'
                  AND f.[effective_date] <= x.[stay_date]
            ) AS q
            WHERE r.[currency] <> r.[property_currency]
            ORDER BY q.[effective_date] DESC
        ) AS fx;

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_rebuild_nights];
        THROW;
    END CATCH;
END;
GO
