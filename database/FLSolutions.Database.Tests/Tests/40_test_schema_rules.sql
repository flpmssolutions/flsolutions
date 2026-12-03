/* Specs: tenant-isolation (tenant_id), analytics-facts (indices, KPIs por canal), guest-data-privacy */
EXEC tSQLt.NewTestClass 'test_schema_rules';
GO

CREATE PROCEDURE [test_schema_rules].[test toda tabla no global tiene tenant_id NOT NULL]
AS
BEGIN
    SELECT s.name + '.' + t.name AS table_name
    INTO #actual
    FROM sys.tables AS t
    JOIN sys.schemas AS s ON s.schema_id = t.schema_id
    WHERE s.name IN ('ops', 'analytics', 'staging')
      AND s.name + '.' + t.name NOT IN (
            -- Tablas globales (spec tenant-isolation)
            'ops.upload_status', 'ops.upload_error_code', 'ops.source_system', 'ops.membership_role', 'ops.subscription_status',
            'ops.subscription_plan', 'ops.platform_setting', 'ops.platform_audit_event', 'ops.prompt_template', 'ops.user_account',
            'analytics.reservation_status', 'analytics.availability_status', 'analytics.fx_rate_type', 'analytics.age_band',
            'analytics.fx_rate_daily', 'analytics.country')
      AND NOT EXISTS (SELECT 1 FROM sys.columns AS c
                      WHERE c.object_id = t.object_id AND c.name = 'tenant_id' AND c.is_nullable = 0);

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test toda tabla con tenant_id tiene filtro de RLS]
AS
BEGIN
    SELECT s.name + '.' + t.name AS table_name
    INTO #actual
    FROM sys.tables AS t
    JOIN sys.schemas AS s ON s.schema_id = t.schema_id
    WHERE s.name IN ('ops', 'analytics', 'staging')
      AND EXISTS (SELECT 1 FROM sys.columns AS c WHERE c.object_id = t.object_id AND c.name = 'tenant_id')
      AND NOT EXISTS (SELECT 1 FROM sys.security_predicates AS p
                      JOIN sys.security_policies AS sp ON sp.object_id = p.object_id
                      WHERE p.target_object_id = t.object_id AND p.predicate_type_desc = 'FILTER' AND sp.is_enabled = 1);

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test noches disponibilidad y KPIs tienen indice por tenant y fecha]
AS
BEGIN
    SELECT x.table_name
    INTO #actual
    FROM (VALUES
        ('analytics.reservation_night', 'stay_date'),
        ('analytics.unit_availability_daily', 'calendar_date'),
        ('analytics.kpi_daily', 'kpi_date'),
        ('analytics.kpi_monthly', 'kpi_month'),
        ('analytics.kpi_channel_daily', 'kpi_date'),
        ('analytics.kpi_channel_monthly', 'kpi_month')
    ) AS x (table_name, date_column)
    WHERE NOT EXISTS (
        SELECT 1
        FROM sys.indexes AS i
        JOIN sys.index_columns AS c1 ON c1.object_id = i.object_id AND c1.index_id = i.index_id AND c1.key_ordinal = 1
        JOIN sys.index_columns AS c2 ON c2.object_id = i.object_id AND c2.index_id = i.index_id AND c2.key_ordinal = 2
        WHERE i.object_id = OBJECT_ID(x.table_name)
          AND COL_NAME(i.object_id, c1.column_id) = 'tenant_id'
          AND COL_NAME(i.object_id, c2.column_id) = x.date_column);

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test los KPIs por canal no tienen columnas de disponibilidad]
AS
BEGIN
    SELECT OBJECT_NAME(c.object_id) + '.' + c.name AS column_name
    INTO #actual
    FROM sys.columns AS c
    WHERE c.object_id IN (OBJECT_ID('analytics.kpi_channel_daily'), OBJECT_ID('analytics.kpi_channel_monthly'))
      AND (c.name LIKE '%available%' OR c.name LIKE '%block%' OR c.name LIKE '%out_of_service%');

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test ninguna tabla tiene columnas de datos personales de huespedes]
AS
BEGIN
    SELECT s.name + '.' + OBJECT_NAME(c.object_id) + '.' + c.name AS column_name
    INTO #actual
    FROM sys.columns AS c
    JOIN sys.tables AS t ON t.object_id = c.object_id
    JOIN sys.schemas AS s ON s.schema_id = t.schema_id
    WHERE s.name IN ('ops', 'analytics', 'staging')
      AND (
            -- Identificadores directos en cualquier tabla
            c.name LIKE '%phone%' OR c.name LIKE '%document%' OR c.name LIKE '%passport%' OR c.name LIKE '%dni%'
         OR c.name LIKE '%address%' OR c.name LIKE '%birth%' OR c.name LIKE '%guest_name%' OR c.name LIKE '%age_years%'
            -- Email solo en la cuenta de usuario de la plataforma (no es un huesped)
         OR (c.name LIKE '%email%' AND NOT (s.name = 'ops' AND t.name = 'user_account')
             -- Preferencias de envio de resumenes, no datos de personas
             AND c.name NOT IN ('is_email_enabled', 'emailed_at_utc'))
            -- Nombres en tablas de reservas / huespedes / staging
         OR (c.name LIKE '%name%' AND t.name IN ('reservation', 'guest_profile', 'reservation_night', 'reservation_status_history'))
          );

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

/*
  Spec guest-data-privacy: niveles mes y anio, grupos chicos sumados en "Otros" (que tambien se oculta
  bajo el umbral). Carga reservas con pais para el tenant A: @spec es una lista "mes|pais|cantidad|estado".
*/
CREATE PROCEDURE [test_schema_rules].[load_guests]
    @tenant_id INT, @property_id INT, @unit_id INT, @upload_id INT, @spec NVARCHAR(MAX)
AS
BEGIN
    DECLARE @r INT, @n INT = 0;
    DECLARE @rows TABLE (month_start DATE, country CHAR(2), qty INT, status VARCHAR(30));
    INSERT INTO @rows
    SELECT CAST(PARSENAME(REPLACE(value, '|', '.'), 4) AS DATE), PARSENAME(REPLACE(value, '|', '.'), 3),
           CAST(PARSENAME(REPLACE(value, '|', '.'), 2) AS INT), PARSENAME(REPLACE(value, '|', '.'), 1)
    FROM STRING_SPLIT(@spec, ';');

    DECLARE @m DATE, @c CHAR(2), @q INT, @s VARCHAR(30), @k INT;
    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR SELECT month_start, country, qty, status FROM @rows;
    OPEN cur; FETCH NEXT FROM cur INTO @m, @c, @q, @s;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @k = 0;
        WHILE @k < @q
        BEGIN
            SET @n += 1; SET @k += 1;
            DECLARE @sid NVARCHAR(100) = CONCAT(N'GM-', @n);
            DECLARE @in DATE = DATEADD(DAY, @n % 27, @m);
            DECLARE @out DATE = DATEADD(DAY, 1, @in);
            EXEC [test_util].[add_reservation] @tenant_id, @property_id, @unit_id, @upload_id, @sid, @in, @out, @s, @r OUTPUT;
            INSERT INTO analytics.guest_profile (tenant_id, reservation_id, country_code) VALUES (@tenant_id, @r, @c);
        END;
        FETCH NEXT FROM cur INTO @m, @c, @q, @s;
    END;
    CLOSE cur; DEALLOCATE cur;
END;
GO

CREATE PROCEDURE [test_schema_rules].[test guest_mix muestra grupos grandes y suma los chicos en Otros]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    UPDATE ops.platform_setting SET setting_value = N'5' WHERE setting_key = 'guest_min_group_size';
    -- Marzo: AR 10, BR 3, CL 3 (+1 cancelada de UY que no cuenta).
    EXEC [test_schema_rules].[load_guests] @a, @pa, @ua, @upa, N'2026-03-01|AR|10|completed;2026-03-01|BR|3|completed;2026-03-01|CL|3|completed;2026-03-01|UY|1|cancelled';

    SELECT dimension_value, dimension_label, reservations_count
    INTO #actual
    FROM bi.guest_mix
    WHERE tenant_id = @a AND period_type = 'month' AND period_start = '2026-03-01' AND dimension = 'country';

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('AR', N'Argentina', 10), ('other', N'Otros', 6);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test guest_mix oculta Otros bajo el umbral y el nivel anual tiene mas detalle]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    UPDATE ops.platform_setting SET setting_value = N'5' WHERE setting_key = 'guest_min_group_size';
    -- Marzo: AR 6, BR 3, UY 1 -> Otros = 4 (se oculta). Abril: AR 5, BR 3 -> Otros = 3 (se oculta).
    -- Anio 2026: AR 11, BR 6 (se muestra), UY 1 -> Otros = 1 (se oculta).
    EXEC [test_schema_rules].[load_guests] @a, @pa, @ua, @upa, N'2026-03-01|AR|6|completed;2026-03-01|BR|3|completed;2026-03-01|UY|1|completed;2026-04-01|AR|5|completed;2026-04-01|BR|3|completed';

    SELECT period_type, period_start, dimension_value, reservations_count
    INTO #actual
    FROM bi.guest_mix
    WHERE tenant_id = @a AND dimension = 'country';

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES
        ('month', '2026-03-01', 'AR', 6),
        ('month', '2026-04-01', 'AR', 5),
        ('year',  '2026-01-01', 'AR', 11),
        ('year',  '2026-01-01', 'BR', 6);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test guest_mix muestra el codigo si el pais no esta en el catalogo]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    UPDATE ops.platform_setting SET setting_value = N'5' WHERE setting_key = 'guest_min_group_size';
    EXEC [test_schema_rules].[load_guests] @a, @pa, @ua, @upa, N'2026-03-01|ZZ|5|completed';

    DECLARE @label NVARCHAR(100) = (SELECT dimension_label FROM bi.guest_mix WHERE tenant_id = @a AND period_type = 'month' AND dimension = 'country');
    EXEC tSQLt.AssertEquals N'ZZ', @label;
END;
GO

CREATE PROCEDURE [test_schema_rules].[test las zonas horarias de las propiedades son validas]
AS
BEGIN
    SELECT p.property_id, p.time_zone
    INTO #actual
    FROM ops.property AS p
    WHERE NOT EXISTS (SELECT 1 FROM sys.time_zone_info AS z WHERE z.name = p.time_zone);

    EXEC tSQLt.AssertEmptyTable '#actual';
END;
GO

CREATE PROCEDURE [test_schema_rules].[test el rango etario fuera del catalogo es rechazado]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        INSERT INTO analytics.guest_profile (tenant_id, reservation_id, age_band_code) VALUES (@a, @ra, '37');
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno;
END;
GO

CREATE PROCEDURE [test_schema_rules].[test una reserva sin datos de huesped se guarda igual]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    INSERT INTO analytics.guest_profile (tenant_id, reservation_id) VALUES (@a, @ra);

    DECLARE @n INT = (SELECT COUNT(*) FROM analytics.guest_profile WHERE reservation_id = @ra AND country_code IS NULL AND age_band_code IS NULL);
    EXEC tSQLt.AssertEquals 1, @n;
END;
GO
