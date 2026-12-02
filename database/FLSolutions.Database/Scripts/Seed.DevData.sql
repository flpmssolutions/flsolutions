/*
  Datos SINTETICOS para dev (design D8 de db-foundation, D11 de import-pipeline).
  Nunca corre fuera de DeployEnvironment = 'dev'.

  Dos tenants deliberadamente distinguibles para las pruebas de aislamiento:
    - Tenant A: "Cabañas del Lago" (ARS, Bariloche, 3 cabañas; Airbnb y algo de Booking; IDs 'A-...';
      la fuente informa precio por noche).
    - Tenant B: "Lofts Palermo"   (USD, CABA, 2 lofts; Booking y algo de Airbnb; IDs 'B-...';
      la fuente informa solo totales -> noches estimadas).
  Usuarios: ana@tenant-a.test (A), bruno@tenant-b.test (B), carla@multi.test (A y B).

  Las reservas se generan de forma DETERMINISTICA (sin NEWID ni RAND) desde hoy -365 hasta hoy +90
  dias y entran por el mismo proceso que los archivos de clientes: staging -> usp_upload_validate ->
  usp_upload_import. Cada tenant tiene ademas 2 filas invalidas a proposito (fechas invertidas y
  unidad desconocida), asi que su carga termina "completada con observaciones".
  Al final se recalculan los KPIs de todo el calendario.

  Idempotente: si el tenant A ya existe, no hace nada. Para regenerar: borrar la base y publicar.
  Las fechas son relativas al dia del deploy (hora de Argentina).
  Corre como db_owner. Fija SESSION_CONTEXT por tenant porque los procedimientos lo exigen.
  Es un unico lote (sin GO) para que el RETURN corte todo el script.
*/
SET NOCOUNT ON;

IF N'$(DeployEnvironment)' <> N'dev'
    RETURN;

IF EXISTS (SELECT 1 FROM [ops].[tenant] WHERE [name] = N'Tenant A — Cabañas del Lago')
    RETURN;

DECLARE @today DATE = CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Argentina Standard Time' AS DATE);
DECLARE @start DATE = DATEADD(DAY, -365, @today);
DECLARE @end   DATE = DATEADD(DAY, 90, @today);
DECLARE @tenant_a INT, @tenant_b INT, @plan_id INT;
DECLARE @user_ana INT, @user_bruno INT, @user_carla INT;
DECLARE @property_a INT, @property_b INT, @unit_type_a INT, @unit_type_b INT;
DECLARE @mapping_a INT, @mapping_b INT, @mapping_version_a INT, @mapping_version_b INT;
DECLARE @upload_a INT, @upload_b INT;

BEGIN TRANSACTION;

/* ---------- Plan y tenants ---------- */
IF NOT EXISTS (SELECT 1 FROM [ops].[subscription_plan] WHERE [plan_code] = 'pilot')
    INSERT INTO [ops].[subscription_plan] ([plan_code], [name], [max_units], [max_users]) VALUES ('pilot', N'Piloto', 10, 2);
SELECT @plan_id = [plan_id] FROM [ops].[subscription_plan] WHERE [plan_code] = 'pilot';

INSERT INTO [ops].[tenant] ([name], [country_code], [base_currency]) VALUES (N'Tenant A — Cabañas del Lago', 'AR', 'ARS');
SET @tenant_a = SCOPE_IDENTITY();
INSERT INTO [ops].[tenant] ([name], [country_code], [base_currency]) VALUES (N'Tenant B — Lofts Palermo', 'AR', 'USD');
SET @tenant_b = SCOPE_IDENTITY();

INSERT INTO [ops].[subscription] ([tenant_id], [plan_id], [status_code], [contracted_units], [started_on], [trial_ends_on])
VALUES (@tenant_a, @plan_id, 'active', 3, DATEADD(DAY, -60, @today), NULL),
       (@tenant_b, @plan_id, 'trial',  2, DATEADD(DAY, -15, @today), DATEADD(DAY, 15, @today));

/* ---------- Usuarios y membresias ---------- */
INSERT INTO [ops].[user_account] ([entra_object_id], [email], [display_name])
VALUES ('A0000000-0000-0000-0000-00000000000A', N'ana@tenant-a.test',   N'Ana (Tenant A)');
SET @user_ana = SCOPE_IDENTITY();
INSERT INTO [ops].[user_account] ([entra_object_id], [email], [display_name])
VALUES ('B0000000-0000-0000-0000-00000000000B', N'bruno@tenant-b.test', N'Bruno (Tenant B)');
SET @user_bruno = SCOPE_IDENTITY();
INSERT INTO [ops].[user_account] ([entra_object_id], [email], [display_name])
VALUES ('C0000000-0000-0000-0000-00000000000C', N'carla@multi.test',    N'Carla (A y B)');
SET @user_carla = SCOPE_IDENTITY();

INSERT INTO [ops].[tenant_membership] ([tenant_id], [user_account_id], [role_code])
VALUES (@tenant_a, @user_ana, 'admin'),
       (@tenant_b, @user_bruno, 'admin'),
       (@tenant_a, @user_carla, 'member'),
       (@tenant_b, @user_carla, 'member');

INSERT INTO [ops].[report_setting] ([tenant_id], [user_account_id], [summary_frequency], [report_currency], [fx_rate_type_code])
VALUES (@tenant_a, @user_ana, 'weekly', 'ARS', NULL),
       (@tenant_b, @user_bruno, 'monthly', 'USD', NULL);

/* ---------- Propiedades, unidades y anuncios ---------- */
INSERT INTO [ops].[property] ([tenant_id], [name], [time_zone], [country_code], [city], [currency])
VALUES (@tenant_a, N'Cabañas del Lago', 'Argentina Standard Time', 'AR', N'San Carlos de Bariloche', 'ARS');
SET @property_a = SCOPE_IDENTITY();
INSERT INTO [ops].[property] ([tenant_id], [name], [time_zone], [country_code], [city], [currency])
VALUES (@tenant_b, N'Lofts Palermo', 'Argentina Standard Time', 'AR', N'Ciudad Autónoma de Buenos Aires', 'USD');
SET @property_b = SCOPE_IDENTITY();

INSERT INTO [ops].[unit_type] ([tenant_id], [property_id], [name], [capacity]) VALUES (@tenant_a, @property_a, N'Cabaña 4 pax', 4);
SET @unit_type_a = SCOPE_IDENTITY();
INSERT INTO [ops].[unit_type] ([tenant_id], [property_id], [name], [capacity]) VALUES (@tenant_b, @property_b, N'Loft 2 pax', 2);
SET @unit_type_b = SCOPE_IDENTITY();

INSERT INTO [ops].[unit] ([tenant_id], [property_id], [unit_type_id], [name], [capacity])
VALUES (@tenant_a, @property_a, @unit_type_a, N'Cabaña 1', 4),
       (@tenant_a, @property_a, @unit_type_a, N'Cabaña 2', 4),
       (@tenant_a, @property_a, @unit_type_a, N'Cabaña 3', 4),
       (@tenant_b, @property_b, @unit_type_b, N'Loft 101', 2),
       (@tenant_b, @property_b, @unit_type_b, N'Loft 102', 2);

-- Titulo del anuncio en el canal -> unidad. Las unidades sin correspondencia se resuelven por nombre.
INSERT INTO [ops].[unit_source_ref] ([tenant_id], [property_id], [unit_id], [source_system_code], [source_unit_ref])
SELECT u.[tenant_id], u.[property_id], u.[unit_id], m.[source_system_code], m.[source_unit_ref]
FROM [ops].[unit] AS u
INNER JOIN (VALUES
    (@tenant_a, N'Cabaña 1', 'airbnb',  N'Cabaña frente al lago con vista'),
    (@tenant_a, N'Cabaña 2', 'airbnb',  N'Cabaña del bosque con parrilla'),
    (@tenant_b, N'Loft 101', 'booking', N'Loft luminoso en Palermo Soho')
) AS m ([tenant_id], [unit_name], [source_system_code], [source_unit_ref])
    ON m.[tenant_id] = u.[tenant_id] AND m.[unit_name] = u.[name];

/* ---------- Mapeos y cargas (en 'validating', como las deja la API) ---------- */
INSERT INTO [ops].[import_mapping] ([tenant_id], [source_system_code], [name]) VALUES (@tenant_a, 'airbnb', N'Export Airbnb');
SET @mapping_a = SCOPE_IDENTITY();
INSERT INTO [ops].[import_mapping] ([tenant_id], [source_system_code], [name]) VALUES (@tenant_b, 'booking', N'Export Booking');
SET @mapping_b = SCOPE_IDENTITY();

INSERT INTO [ops].[mapping_version] ([tenant_id], [import_mapping_id], [version_number], [source_id_column], [column_map], [approved_by_user_account_id], [approved_at_utc])
VALUES (@tenant_a, @mapping_a, 1, N'Código de confirmación',
        N'{"source_reservation_id":"Código de confirmación","check_in":"Fecha de inicio","check_out":"Fecha de finalización","lodging_amount":"Ingresos"}',
        @user_ana, SYSUTCDATETIME());
SET @mapping_version_a = SCOPE_IDENTITY();
INSERT INTO [ops].[mapping_version] ([tenant_id], [import_mapping_id], [version_number], [source_id_column], [column_map], [approved_by_user_account_id], [approved_at_utc])
VALUES (@tenant_b, @mapping_b, 1, N'Número de reserva',
        N'{"source_reservation_id":"Número de reserva","check_in":"Entrada","check_out":"Salida","total_amount":"Precio"}',
        @user_bruno, SYSUTCDATETIME());
SET @mapping_version_b = SCOPE_IDENTITY();

INSERT INTO [ops].[upload_batch] ([tenant_id], [source_system_code], [mapping_version_id], [uploaded_by_user_account_id], [file_name], [blob_path], [file_hash], [file_size_bytes], [status_code])
VALUES (@tenant_a, 'airbnb', @mapping_version_a, @user_ana, N'airbnb_reservas_sinteticas.csv', N'seed/airbnb_reservas_sinteticas.csv', HASHBYTES('SHA2_256', N'seed-tenant-a'), 48000, 'validating');
SET @upload_a = SCOPE_IDENTITY();
INSERT INTO [ops].[upload_batch] ([tenant_id], [source_system_code], [mapping_version_id], [uploaded_by_user_account_id], [file_name], [blob_path], [file_hash], [file_size_bytes], [status_code])
VALUES (@tenant_b, 'booking', @mapping_version_b, @user_bruno, N'booking_reservas_sinteticas.xlsx', N'seed/booking_reservas_sinteticas.xlsx', HASHBYTES('SHA2_256', N'seed-tenant-b'), 36000, 'validating');
SET @upload_b = SCOPE_IDENTITY();

/* ---------- Tipos de cambio sinteticos (globales): oficial y MEP el dia 1 de cada mes ---------- */
;WITH [months] AS
(
    SELECT [m] FROM (VALUES (0), (1), (2), (3), (4), (5), (6), (7), (8), (9), (10), (11), (12), (13), (14), (15), (16)) AS v ([m])
)
MERGE [analytics].[fx_rate_daily] AS t
USING
(
    SELECT 'USD' AS [from_currency], 'ARS' AS [to_currency], r.[rate_type_code],
           DATEADD(MONTH, mo.[m], DATEFROMPARTS(YEAR(@start), MONTH(@start), 1)) AS [effective_date],
           CAST(CASE r.[rate_type_code] WHEN 'official' THEN 900 + 25 * mo.[m] ELSE ROUND((900 + 25 * mo.[m]) * 1.15, 0) END AS DECIMAL(19, 8)) AS [rate],
           N'Sintético (dev)' AS [source]
    FROM [months] AS mo
    CROSS JOIN (VALUES ('official'), ('mep')) AS r ([rate_type_code])
) AS s
ON t.[from_currency] = s.[from_currency] AND t.[to_currency] = s.[to_currency]
   AND t.[rate_type_code] = s.[rate_type_code] AND t.[effective_date] = s.[effective_date]
WHEN NOT MATCHED BY TARGET THEN
    INSERT ([from_currency], [to_currency], [rate_type_code], [effective_date], [rate], [source])
    VALUES (s.[from_currency], s.[to_currency], s.[rate_type_code], s.[effective_date], s.[rate], s.[source]);

/* ---------- Estadias generadas por unidad (determinístico) ---------- */
CREATE TABLE #stay
(
    [tenant_id] INT NOT NULL, [unit_name] NVARCHAR(100) COLLATE DATABASE_DEFAULT NOT NULL, [seed] INT NOT NULL,
    [k] INT NOT NULL, [check_in] DATE NOT NULL, [check_out] DATE NOT NULL
);

;WITH [units] AS
(
    SELECT u.[tenant_id], u.[name], CAST(ROW_NUMBER() OVER (ORDER BY u.[unit_id]) AS INT) AS [seed]
    FROM [ops].[unit] AS u
    WHERE u.[tenant_id] IN (@tenant_a, @tenant_b)
),
[stays] AS
(
    -- Primera estadia: arranca 0-2 dias despues del inicio; dura 2-6 noches.
    SELECT x.[tenant_id], x.[name], x.[seed], 0 AS [k],
           DATEADD(DAY, x.[seed] % 3, @start) AS [check_in],
           DATEADD(DAY, x.[seed] % 3 + 2 + (x.[seed] * 3) % 5, @start) AS [check_out]
    FROM [units] AS x
    UNION ALL
    -- Siguiente: hueco de 0-4 dias y 2-6 noches, segun posicion y unidad.
    SELECT s.[tenant_id], s.[name], s.[seed], s.[k] + 1,
           DATEADD(DAY, (s.[k] * 7 + s.[seed]) % 5, s.[check_out]),
           DATEADD(DAY, (s.[k] * 7 + s.[seed]) % 5 + 2 + ((s.[k] + 1) * 5 + s.[seed] * 3) % 5, s.[check_out])
    FROM [stays] AS s
    WHERE s.[check_out] < @end
)
INSERT INTO #stay ([tenant_id], [unit_name], [seed], [k], [check_in], [check_out])
SELECT [tenant_id], [name], [seed], [k], [check_in], [check_out]
FROM [stays]
WHERE [check_in] < @end
OPTION (MAXRECURSION 500);

/* ---------- Filas de staging ---------- */
;WITH [rows] AS
(
    SELECT s.*,
           CASE WHEN s.[tenant_id] = @tenant_a
                THEN CASE WHEN s.[k] % 4 = 3 THEN 'booking' ELSE 'airbnb' END
                ELSE CASE WHEN s.[k] % 5 = 2 THEN 'airbnb' ELSE 'booking' END
           END AS [channel],
           CASE WHEN s.[k] % 12 = 5 THEN 'cancelled'
                WHEN s.[k] % 33 = 17 AND s.[check_in] <= @today THEN 'no_show'
                WHEN s.[check_out] <= @today THEN 'completed'
                WHEN s.[check_in] <= @today THEN 'in_house'
                ELSE 'confirmed'
           END AS [status_code],
           DATEDIFF(DAY, s.[check_in], s.[check_out]) AS [nights],
           -- Tarifa por noche: Bariloche con temporada alta en invierno y verano e inflacion mensual en ARS;
           -- Palermo en USD con temporada de primavera/verano.
           CASE WHEN s.[tenant_id] = @tenant_a
                THEN ROUND(85000 * CASE MONTH(s.[check_in]) WHEN 1 THEN 1.45 WHEN 2 THEN 1.35 WHEN 7 THEN 1.5 WHEN 8 THEN 1.15
                                                            WHEN 12 THEN 1.1 WHEN 3 THEN 1.05 ELSE 0.9 END
                                 * (1 + 0.025 * DATEDIFF(MONTH, @start, s.[check_in])), -2)
                ELSE ROUND(120 * CASE MONTH(s.[check_in]) WHEN 12 THEN 1.25 WHEN 11 THEN 1.2 WHEN 10 THEN 1.15 WHEN 1 THEN 1.15
                                                          WHEN 2 THEN 1.1 WHEN 3 THEN 1.1 ELSE 0.95 END, 2)
           END AS [rate],
           ROW_NUMBER() OVER (PARTITION BY s.[tenant_id] ORDER BY s.[check_in], s.[unit_name]) AS [rn]
    FROM #stay AS s
)
INSERT INTO [staging].[reservation]
    ([tenant_id], [upload_id], [source_row_number], [row_hash], [source_system_code], [source_reservation_id], [source_unit_ref],
     [source_status_raw], [status_code], [booked_at_source], [check_in], [check_out], [adults], [children], [guest_country_code], [age_band_code],
     [currency], [total_amount], [lodging_amount], [commission_amount], [nightly_rate_provided])
SELECT
    r.[tenant_id],
    CASE WHEN r.[tenant_id] = @tenant_a THEN @upload_a ELSE @upload_b END,
    CAST(r.[rn] AS INT),
    0x00,   -- la huella se calcula al final, con los valores definitivos
    r.[channel],
    CONCAT(CASE WHEN r.[tenant_id] = @tenant_a THEN 'A-' ELSE 'B-' END,
           CASE r.[channel] WHEN 'airbnb' THEN 'HM' ELSE 'BK' END,
           RIGHT(CONCAT('00000', r.[rn]), 5)),
    CASE
        WHEN r.[tenant_id] = @tenant_a AND r.[channel] = 'airbnb' AND r.[unit_name] = N'Cabaña 1' THEN N'Cabaña frente al lago con vista'
        WHEN r.[tenant_id] = @tenant_a AND r.[channel] = 'airbnb' AND r.[unit_name] = N'Cabaña 2' THEN N'Cabaña del bosque con parrilla'
        WHEN r.[tenant_id] = @tenant_b AND r.[channel] = 'booking' AND r.[unit_name] = N'Loft 101' THEN N'Loft luminoso en Palermo Soho'
        ELSE r.[unit_name]
    END,
    r.[status_code],
    r.[status_code],
    DATEADD(HOUR, 10, CAST(DATEADD(DAY, -(3 + (r.[k] * 11 + r.[seed] * 7) % 60), r.[check_in]) AS DATETIME2(3))),
    r.[check_in], r.[check_out],
    CASE WHEN r.[tenant_id] = @tenant_a THEN 1 + (r.[k] + r.[seed]) % 3 ELSE 1 + r.[k] % 2 END,
    CASE WHEN r.[tenant_id] = @tenant_a AND (r.[k] + r.[seed]) % 3 = 0 THEN 1 ELSE 0 END,
    CASE WHEN r.[tenant_id] = @tenant_a
         THEN CHOOSE(r.[k] % 8 + 1, 'AR', 'AR', 'AR', 'BR', 'AR', 'CL', 'AR', 'UY')
         ELSE CHOOSE(r.[k] % 8 + 1, 'US', 'AR', 'ES', 'BR', 'FR', 'DE', 'UY', 'GB')
    END,
    CHOOSE(r.[k] % 6 + 1, '25-34', '35-44', '45-54', '18-24', '55-64', '35-44'),
    CASE WHEN r.[tenant_id] = @tenant_a THEN 'ARS' ELSE 'USD' END,
    r.[rate] * r.[nights],
    -- Tenant A informa por noche; Tenant B solo totales.
    CASE WHEN r.[tenant_id] = @tenant_a THEN r.[rate] ELSE r.[rate] * r.[nights] END,
    CASE WHEN r.[tenant_id] = @tenant_a THEN r.[rate] ELSE r.[rate] * r.[nights] END * CASE r.[channel] WHEN 'airbnb' THEN 0.03 ELSE 0.15 END,
    CASE WHEN r.[tenant_id] = @tenant_a THEN 1 ELSE 0 END
FROM [rows] AS r;

/* Una reserva futura del Tenant A en USD, para ejercitar la conversion a ARS. */
;WITH [usd] AS
(
    SELECT TOP (1) s.*
    FROM [staging].[reservation] AS s
    WHERE s.[upload_id] = @upload_a AND s.[source_unit_ref] = N'Cabaña 3' AND s.[status_code] = 'confirmed'
    ORDER BY s.[source_row_number]
)
UPDATE [usd]
SET [currency] = 'USD', [lodging_amount] = 95, [commission_amount] = 95 * 0.15,
    [total_amount] = 95 * DATEDIFF(DAY, [check_in], [check_out]);

/* Dos filas invalidas por tenant: fechas invertidas y unidad no configurada. */
INSERT INTO [staging].[reservation]
    ([tenant_id], [upload_id], [source_row_number], [row_hash], [source_system_code], [source_reservation_id], [source_unit_ref],
     [source_status_raw], [status_code], [check_in], [check_out], [currency], [total_amount], [lodging_amount], [nightly_rate_provided])
SELECT x.[tenant_id], x.[upload_id], m.[max_row] + x.[offset], 0x00, x.[channel], x.[source_reservation_id], x.[unit_ref],
       'confirmed', 'confirmed', DATEADD(DAY, x.[in_days], @today), DATEADD(DAY, x.[out_days], @today), x.[currency], x.[amount], x.[amount], 0
FROM (VALUES
    (@tenant_a, @upload_a, 1, 'airbnb',  N'A-HM99901', N'Cabaña 1',                    40, 37, 'ARS', 250000),
    (@tenant_a, @upload_a, 2, 'airbnb',  N'A-HM99902', N'Departamento sin configurar', 45, 48, 'ARS', 250000),
    (@tenant_b, @upload_b, 1, 'booking', N'B-BK99901', N'Loft 101',                    40, 37, 'USD', 360),
    (@tenant_b, @upload_b, 2, 'booking', N'B-BK99902', N'Monoambiente nuevo',          45, 48, 'USD', 360)
) AS x ([tenant_id], [upload_id], [offset], [channel], [source_reservation_id], [unit_ref], [in_days], [out_days], [currency], [amount])
CROSS APPLY (SELECT MAX([source_row_number]) AS [max_row] FROM [staging].[reservation] WHERE [upload_id] = x.[upload_id]) AS m;

/* Huella tecnica de cada fila con sus valores definitivos. */
UPDATE [staging].[reservation]
SET [row_hash] = HASHBYTES('SHA2_256', CONCAT_WS(N'|', [source_system_code], [source_reservation_id], [source_unit_ref], [status_code],
                                                 [booked_at_source], [check_in], [check_out], [currency], [total_amount], [lodging_amount],
                                                 [commission_amount], [nightly_rate_provided], [guest_country_code], [age_band_code], [adults], [children]))
WHERE [upload_id] IN (@upload_a, @upload_b);

COMMIT TRANSACTION;

/* ---------- Proceso real por tenant: validar, importar y recalcular KPIs de todo el calendario ---------- */
DECLARE @kpi_from DATE = DATEFROMPARTS(YEAR(DATEADD(DAY, -70, @start)), MONTH(DATEADD(DAY, -70, @start)), 1);
DECLARE @kpi_to   DATE = EOMONTH(@today, 12);

EXEC sys.sp_set_session_context @key = N'tenant_id', @value = @tenant_a;
EXEC [analytics].[usp_upload_validate] @upload_id = @upload_a;
EXEC [analytics].[usp_upload_import] @upload_id = @upload_a;
EXEC [analytics].[usp_kpi_refresh] @from_date = @kpi_from, @to_date = @kpi_to;

EXEC sys.sp_set_session_context @key = N'tenant_id', @value = @tenant_b;
EXEC [analytics].[usp_upload_validate] @upload_id = @upload_b;
EXEC [analytics].[usp_upload_import] @upload_id = @upload_b;
EXEC [analytics].[usp_kpi_refresh] @from_date = @kpi_from, @to_date = @kpi_to;

EXEC sys.sp_set_session_context @key = N'tenant_id', @value = NULL;
