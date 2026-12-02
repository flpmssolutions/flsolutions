/*
  Recalcula la disponibilidad derivada de un conjunto de unidades del tenant de la sesion (design D6).

  Calendario de cada unidad: desde el primer dia del mes de su primera noche (o del mes actual
  si no tiene noches) hasta el ultimo dia del mes 12 meses despues de hoy, con "hoy" en la zona
  horaria de la propiedad. Se reconstruye el calendario completo de cada unidad:
    1. Borra las filas 'derived' de la unidad.
    2. 'occupied' (con la reserva) donde hay una noche y no hay fila 'file' o 'manual' ese dia.
       Si dos reservas se superponen en la misma unidad y dia, queda la de menor ID.
    3. 'available' en el resto de los dias del calendario sin fila.
  Las filas 'file' y 'manual' (bloqueos) no se tocan.

  @as_of_utc: momento de referencia para "hoy" (por defecto, ahora). Permite tests con fecha fija.
*/
CREATE PROCEDURE [analytics].[usp_unit_availability_rebuild]
    @unit_ids  [analytics].[id_list] READONLY,
    @as_of_utc DATETIME2(3) = NULL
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

    DECLARE @now_utc DATETIME2(3) = COALESCE(@as_of_utc, SYSUTCDATETIME());

    CREATE TABLE #calendar
    (
        [unit_id]     INT  NOT NULL PRIMARY KEY,
        [property_id] INT  NOT NULL,
        [start_date]  DATE NOT NULL,
        [end_date]    DATE NOT NULL
    );

    INSERT INTO #calendar ([unit_id], [property_id], [start_date], [end_date])
    SELECT u.[unit_id], u.[property_id],
           DATEFROMPARTS(YEAR(COALESCE(fn.[first_night], t.[local_today])), MONTH(COALESCE(fn.[first_night], t.[local_today])), 1),
           EOMONTH(t.[local_today], 12)
    FROM [ops].[unit] AS u
    INNER JOIN @unit_ids AS i ON i.[id] = u.[unit_id]
    INNER JOIN [ops].[property] AS p ON p.[tenant_id] = u.[tenant_id] AND p.[property_id] = u.[property_id]
    CROSS APPLY (SELECT CAST(CAST(@now_utc AS DATETIMEOFFSET(3)) AT TIME ZONE p.[time_zone] AS DATE) AS [local_today]) AS t
    OUTER APPLY
    (
        SELECT MIN(n.[stay_date]) AS [first_night]
        FROM [analytics].[reservation_night] AS n
        WHERE n.[tenant_id] = u.[tenant_id] AND n.[unit_id] = u.[unit_id]
    ) AS fn
    WHERE u.[tenant_id] = @tenant_id;

    DECLARE @trancount INT = @@TRANCOUNT;
    BEGIN TRY
        IF @trancount = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [sp_availability_rebuild];

        DELETE a
        FROM [analytics].[unit_availability_daily] AS a
        INNER JOIN #calendar AS c ON c.[unit_id] = a.[unit_id]
        WHERE a.[tenant_id] = @tenant_id AND a.[status_source] = 'derived';

        ;WITH [occupied] AS
        (
            SELECT n.[property_id], n.[unit_id], n.[stay_date], n.[reservation_id],
                   ROW_NUMBER() OVER (PARTITION BY n.[unit_id], n.[stay_date] ORDER BY n.[reservation_id]) AS [rn]
            FROM [analytics].[reservation_night] AS n
            INNER JOIN #calendar AS c ON c.[unit_id] = n.[unit_id]
            WHERE n.[tenant_id] = @tenant_id
              AND n.[stay_date] BETWEEN c.[start_date] AND c.[end_date]
        )
        INSERT INTO [analytics].[unit_availability_daily]
            ([tenant_id], [property_id], [unit_id], [calendar_date], [availability_status_code], [reservation_id], [status_source], [updated_at_utc])
        SELECT @tenant_id, o.[property_id], o.[unit_id], o.[stay_date], 'occupied', o.[reservation_id], 'derived', @now_utc
        FROM [occupied] AS o
        WHERE o.[rn] = 1
          AND NOT EXISTS
          (
              SELECT 1 FROM [analytics].[unit_availability_daily] AS a
              WHERE a.[tenant_id] = @tenant_id AND a.[unit_id] = o.[unit_id] AND a.[calendar_date] = o.[stay_date]
          );

        ;WITH [digits] AS
        (
            SELECT [d] FROM (VALUES (0), (1), (2), (3), (4), (5), (6), (7), (8), (9)) AS v ([d])
        ),
        [numbers] AS
        (
            SELECT a.[d] + b.[d] * 10 + c.[d] * 100 + e.[d] * 1000 AS [n]
            FROM [digits] AS a CROSS JOIN [digits] AS b CROSS JOIN [digits] AS c CROSS JOIN [digits] AS e
        )
        INSERT INTO [analytics].[unit_availability_daily]
            ([tenant_id], [property_id], [unit_id], [calendar_date], [availability_status_code], [reservation_id], [status_source], [updated_at_utc])
        SELECT @tenant_id, c.[property_id], c.[unit_id], d.[calendar_date], 'available', NULL, 'derived', @now_utc
        FROM #calendar AS c
        INNER JOIN [numbers] AS nb ON nb.[n] <= DATEDIFF(DAY, c.[start_date], c.[end_date])
        CROSS APPLY (SELECT DATEADD(DAY, nb.[n], c.[start_date]) AS [calendar_date]) AS d
        WHERE NOT EXISTS
        (
            SELECT 1 FROM [analytics].[unit_availability_daily] AS a
            WHERE a.[tenant_id] = @tenant_id AND a.[unit_id] = c.[unit_id] AND a.[calendar_date] = d.[calendar_date]
        );

        IF @trancount = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (XACT_STATE() = 1 AND @trancount = 0)
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [sp_availability_rebuild];
        THROW;
    END CATCH;
END;
GO
