/*
  Deriva el estado efectivo de las reservas por fechas (spec reservation-lifecycle, design D7).

  Reglas, con "hoy" = fecha local en la zona horaria de cada propiedad:
    - confirmed y check_in <= hoy < check_out       -> in_house
    - confirmed o in_house y check_out <= hoy        -> completed
  Nunca toca completed, cancelled ni no_show.
  Cada cambio se registra en reservation_status_history con origen 'system' y sin carga.

  Alcance: opera sobre las filas que el RLS deja ver, es decir, el tenant fijado en
  SESSION_CONTEXT. El job nocturno lo ejecuta de a un tenant; la ingesta, despues de cada carga.
  Idempotente: una segunda ejecucion con la misma fecha no cambia nada.

  @as_of_utc: momento de referencia (por defecto, ahora). Permite tests con fecha fija.
  @reservations_changed (OUTPUT): cantidad de reservas que cambiaron de estado.
*/
CREATE PROCEDURE [analytics].[usp_reservation_refresh_effective_status]
    @as_of_utc DATETIME2(3) = NULL,
    @reservations_changed INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @now_utc DATETIME2(3) = COALESCE(@as_of_utc, SYSUTCDATETIME());

    DECLARE @changes TABLE
    (
        [tenant_id]        INT         NOT NULL,
        [reservation_id]   INT         NOT NULL,
        [from_status_code] VARCHAR(30) NOT NULL,
        [to_status_code]   VARCHAR(30) NOT NULL
    );

    BEGIN TRANSACTION;

    UPDATE r
    SET r.[effective_status_code]           = x.[new_status_code],
        r.[effective_status_origin]         = 'system',
        r.[effective_status_changed_at_utc] = @now_utc,
        r.[updated_at_utc]                  = @now_utc
    OUTPUT inserted.[tenant_id], inserted.[reservation_id], deleted.[effective_status_code], inserted.[effective_status_code]
        INTO @changes ([tenant_id], [reservation_id], [from_status_code], [to_status_code])
    FROM [analytics].[reservation] AS r
    INNER JOIN [ops].[property] AS p
        ON p.[tenant_id] = r.[tenant_id]
       AND p.[property_id] = r.[property_id]
    CROSS APPLY
    (
        SELECT CAST(CAST(@now_utc AS DATETIMEOFFSET(3)) AT TIME ZONE p.[time_zone] AS DATE) AS [local_today]
    ) AS t
    CROSS APPLY
    (
        SELECT CASE
                   WHEN r.[check_out] <= t.[local_today] THEN 'completed'
                   WHEN r.[effective_status_code] = 'confirmed' AND r.[check_in] <= t.[local_today] THEN 'in_house'
               END AS [new_status_code]
    ) AS x
    WHERE r.[effective_status_code] IN ('confirmed', 'in_house')
      AND x.[new_status_code] IS NOT NULL
      AND x.[new_status_code] <> r.[effective_status_code];

    INSERT INTO [analytics].[reservation_status_history]
        ([tenant_id], [reservation_id], [from_status_code], [to_status_code], [origin], [source_changed_at], [recorded_at_utc], [upload_id])
    SELECT c.[tenant_id], c.[reservation_id], c.[from_status_code], c.[to_status_code], 'system', NULL, @now_utc, NULL
    FROM @changes AS c;

    COMMIT TRANSACTION;

    SELECT @reservations_changed = COUNT(*) FROM @changes;
END;
GO
