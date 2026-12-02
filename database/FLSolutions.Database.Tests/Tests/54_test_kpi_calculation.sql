/*
  Spec: kpi-calculation. Datos cargados por el proceso real o, para disponibilidad con bloqueos,
  con filas 'manual' y usp_unit_availability_rebuild. Todo como app_job con fecha fija 2026-03-15.
  Tenant A: propiedad en ARS con politica por defecto (bloqueos del propietario fuera del denominador).
*/
EXEC tSQLt.NewTestClass 'test_kpi_calculation';
GO

CREATE PROCEDURE [test_kpi_calculation].[refresh]
    @tenant_id INT, @from DATE, @to DATE
AS
BEGIN
    DECLARE @err NVARCHAR(4000);
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_kpi_refresh @from_date = ''', CONVERT(CHAR(10), @from, 23), N''', @to_date = ''', CONVERT(CHAR(10), @to, 23), N''';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @err OUTPUT;
    IF @err IS NOT NULL EXEC tSQLt.Fail N'usp_kpi_refresh: ', @err;
END;
GO

/* Agrega dos unidades a la propiedad A y recalcula la disponibilidad de las tres (con bloqueos ya cargados). */
CREATE PROCEDURE [test_kpi_calculation].[three_units]
    @tenant_id INT, @property_id INT, @unit_1 INT,
    @unit_2 INT OUTPUT, @unit_3 INT OUTPUT
AS
BEGIN
    INSERT INTO ops.unit (tenant_id, property_id, name) VALUES (@tenant_id, @property_id, N'TEST Unidad A2');
    SET @unit_2 = SCOPE_IDENTITY();
    INSERT INTO ops.unit (tenant_id, property_id, name) VALUES (@tenant_id, @property_id, N'TEST Unidad A3');
    SET @unit_3 = SCOPE_IDENTITY();
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[rebuild_availability]
    @tenant_id INT, @unit_1 INT, @unit_2 INT, @unit_3 INT
AS
BEGIN
    DECLARE @err NVARCHAR(4000);
    DECLARE @sql NVARCHAR(600) = CONCAT(N'DECLARE @ids analytics.id_list; INSERT INTO @ids VALUES (', @unit_1, N'), (', @unit_2, N'), (', @unit_3, N'); ',
                                        N'EXEC analytics.usp_unit_availability_rebuild @unit_ids = @ids, @as_of_utc = ''2026-03-15T15:00:00'';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @err OUTPUT;
    IF @err IS NOT NULL EXEC tSQLt.Fail N'usp_unit_availability_rebuild: ', @err;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test recalcular dos veces da el mismo resultado sin duplicados]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13', @lodging = 300, @booked_at = '2026-03-01';
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    EXEC [test_kpi_calculation].[refresh] @a, '2026-03-01', '2026-04-30';
    SELECT kpi_date, nights_available, nights_occupied, lodging_revenue, reservations_created INTO #first FROM analytics.kpi_daily WHERE tenant_id = @a;
    SELECT kpi_month, nights_available, nights_occupied, lodging_revenue INTO #first_month FROM analytics.kpi_monthly WHERE tenant_id = @a;
    EXEC [test_kpi_calculation].[refresh] @a, '2026-03-01', '2026-04-30';
    SELECT kpi_date, nights_available, nights_occupied, lodging_revenue, reservations_created INTO #second FROM analytics.kpi_daily WHERE tenant_id = @a;
    SELECT kpi_month, nights_available, nights_occupied, lodging_revenue INTO #second_month FROM analytics.kpi_monthly WHERE tenant_id = @a;

    EXEC tSQLt.AssertEqualsTable '#first', '#second';
    EXEC tSQLt.AssertEqualsTable '#first_month', '#second_month';
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test un rango parcial recompone el mes completo]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13', @lodging = 300;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    EXEC [test_kpi_calculation].[refresh] @a, '2026-04-10', '2026-04-12';

    DECLARE @available INT, @occupied INT, @lodging DECIMAL(19, 4), @daily_sum INT;
    SELECT @available = nights_available, @occupied = nights_occupied, @lodging = lodging_revenue
    FROM analytics.kpi_monthly WHERE tenant_id = @a AND kpi_month = '2026-04-01';
    SELECT @daily_sum = SUM(nights_occupied) FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date BETWEEN '2026-04-01' AND '2026-04-30';

    EXEC tSQLt.AssertEquals 30, @available, N'Abril completo: 30 noches de una unidad';
    EXEC tSQLt.AssertEquals 3, @occupied;
    EXEC tSQLt.AssertEquals @daily_sum, @occupied, N'El mensual es la suma de los diarios';
    EXEC tSQLt.AssertEquals 300.0000, @lodging;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test un dia sin reservas cuenta en el denominador]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @u2 INT, @u3 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_kpi_calculation].[three_units] @a, @pa, @ua, @u2 OUTPUT, @u3 OUTPUT;
    EXEC [test_kpi_calculation].[rebuild_availability] @a, @ua, @u2, @u3;

    EXEC [test_kpi_calculation].[refresh] @a, '2026-04-05', '2026-04-05';

    DECLARE @available INT, @occupied INT, @rows INT;
    SELECT @rows = COUNT(*), @available = MAX(nights_available), @occupied = MAX(nights_occupied)
    FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-05';
    EXEC tSQLt.AssertEquals 1, @rows;
    EXEC tSQLt.AssertEquals 3, @available;
    EXEC tSQLt.AssertEquals 0, @occupied;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test fuera de servicio sale del denominador y mantenimiento cuenta]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @u2 INT, @u3 INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_kpi_calculation].[three_units] @a, @pa, @ua, @u2 OUTPUT, @u3 OUTPUT;
    -- 10/4: U2 fuera de servicio, U3 en mantenimiento, U1 ocupada.
    INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code, status_source)
    VALUES (@a, @pa, @u2, '2026-04-10', 'out_of_service', 'manual'), (@a, @pa, @u3, '2026-04-10', 'maintenance_block', 'manual');
    EXEC [test_kpi_calculation].[rebuild_availability] @a, @ua, @u2, @u3;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-11', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @available INT, @occupied INT, @oos INT, @maintenance INT;
    SELECT @available = nights_available, @occupied = nights_occupied, @oos = nights_out_of_service, @maintenance = nights_maintenance_block
    FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';
    EXEC tSQLt.AssertEquals 2, @available, N'3 unidades - 1 fuera de servicio (mantenimiento cuenta)';
    EXEC tSQLt.AssertEquals 1, @occupied;
    EXEC tSQLt.AssertEquals 1, @oos;
    EXEC tSQLt.AssertEquals 1, @maintenance;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test el bloqueo del propietario no es disponible con la politica por defecto]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @u2 INT, @u3 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_kpi_calculation].[three_units] @a, @pa, @ua, @u2 OUTPUT, @u3 OUTPUT;
    INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code, status_source)
    VALUES (@a, @pa, @u2, '2026-04-10', 'owner_block', 'manual');
    EXEC [test_kpi_calculation].[rebuild_availability] @a, @ua, @u2, @u3;

    EXEC [test_kpi_calculation].[refresh] @a, '2026-04-10', '2026-04-10';
    DECLARE @available INT, @owner INT;
    SELECT @available = nights_available, @owner = nights_owner_block FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';

    -- Con la politica cambiada el bloqueo vuelve al denominador.
    UPDATE ops.property SET exclude_owner_block_from_availability = 0 WHERE property_id = @pa;
    EXEC [test_kpi_calculation].[refresh] @a, '2026-04-10', '2026-04-10';
    DECLARE @available_included INT = (SELECT nights_available FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10');

    EXEC tSQLt.AssertEquals 2, @available;
    EXEC tSQLt.AssertEquals 1, @owner;
    EXEC tSQLt.AssertEquals 3, @available_included;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test una noche estimada aporta su ingreso y marca el dia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @lodging DECIMAL(19, 4), @estimated BIT, @currency CHAR(3), @month_estimated BIT;
    SELECT @lodging = lodging_revenue, @estimated = has_estimated_amounts, @currency = report_currency
    FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';
    SELECT @month_estimated = has_estimated_amounts FROM analytics.kpi_monthly WHERE tenant_id = @a AND kpi_month = '2026-04-01';
    EXEC tSQLt.AssertEquals 33.3300, @lodging;
    EXEC tSQLt.AssertEquals 1, @estimated;
    EXEC tSQLt.AssertEquals 1, @month_estimated;
    EXEC tSQLt.AssertEquals 'ARS', @currency, N'Moneda de la propiedad';
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test una noche en otra moneda se suma convertida]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
    VALUES ('USD', 'ARS', 'official', '2026-04-10', 1000, N'test');   -- del mismo dia: gana sobre cualquier cotizacion sintetica anterior
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-11', @currency = 'USD', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @lodging DECIMAL(19, 4), @rate_type VARCHAR(20);
    SELECT @lodging = lodging_revenue, @rate_type = fx_rate_type_code FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';
    EXEC tSQLt.AssertEquals 100000.0000, @lodging;
    EXEC tSQLt.AssertEquals 'official', @rate_type;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test la anticipacion se cuenta el dia de la reserva]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-03-11', '2026-03-13', @lodging = 100, @booked_at = '2026-03-01T10:30:00';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'K-2', N'TEST Unidad A', 'confirmed', '2026-03-20', '2026-03-22', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @created INT, @lead_sum BIGINT, @lead_n INT, @total_created INT;
    SELECT @created = reservations_created, @lead_sum = lead_time_days_sum, @lead_n = lead_time_reservations
    FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-03-01';
    SELECT @total_created = SUM(reservations_created) FROM analytics.kpi_daily WHERE tenant_id = @a;
    EXEC tSQLt.AssertEquals 1, @created;
    EXEC tSQLt.AssertEquals 10, @lead_sum;
    EXEC tSQLt.AssertEquals 1, @lead_n;
    EXEC tSQLt.AssertEquals 1, @total_created, N'La reserva sin fecha de reserva no cuenta como creada';
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test la suma por canal coincide con la propiedad]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @u2 INT, @u3 INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_kpi_calculation].[three_units] @a, @pa, @ua, @u2 OUTPUT, @u3 OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A',  'confirmed', '2026-04-10', '2026-04-11', @lodging = 100, @commission = 15;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'K-2', N'TEST Unidad A2', 'confirmed', '2026-04-10', '2026-04-11', @lodging = 120, @commission = 18, @source_system_code = 'booking';
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    SELECT source_system_code, nights_sold, lodging_revenue, commission_amount
    INTO #actual FROM analytics.kpi_channel_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('airbnb', 1, 100, 15), ('booking', 1, 120, 18);

    DECLARE @occupied INT, @lodging DECIMAL(19, 4);
    SELECT @occupied = nights_occupied, @lodging = lodging_revenue FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-10';
    DECLARE @month_nights INT = (SELECT SUM(nights_sold) FROM analytics.kpi_channel_monthly WHERE tenant_id = @a AND kpi_month = '2026-04-01');

    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
    EXEC tSQLt.AssertEquals 2, @occupied;
    EXEC tSQLt.AssertEquals 220.0000, @lodging;
    EXEC tSQLt.AssertEquals 2, @month_nights;
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test cada fila guarda la version y la fecha de calculo]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-11', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @bad INT = (
        SELECT COUNT(*) FROM (
            SELECT calc_version, calculated_at_utc FROM analytics.kpi_daily WHERE tenant_id = @a
            UNION ALL SELECT calc_version, calculated_at_utc FROM analytics.kpi_monthly WHERE tenant_id = @a
            UNION ALL SELECT calc_version, calculated_at_utc FROM analytics.kpi_channel_daily WHERE tenant_id = @a
            UNION ALL SELECT calc_version, calculated_at_utc FROM analytics.kpi_channel_monthly WHERE tenant_id = @a
        ) AS k WHERE calc_version <> '1' OR calculated_at_utc IS NULL);
    DECLARE @rows INT = (SELECT COUNT(*) FROM analytics.kpi_daily WHERE tenant_id = @a);
    EXEC tSQLt.AssertEquals 0, @bad;
    IF @rows = 0 EXEC tSQLt.Fail N'La importacion debe haber calculado KPIs';
END;
GO

CREATE PROCEDURE [test_kpi_calculation].[test una carga actualiza los KPIs del dia y del mes]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'K-1', N'TEST Unidad A', 'confirmed', '2026-04-01', '2026-04-03', @lodging = 200;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';
    DECLARE @before INT = (SELECT nights_occupied FROM analytics.kpi_monthly WHERE tenant_id = @a AND kpi_month = '2026-04-01');

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'K-2', N'TEST Unidad A', 'confirmed', '2026-04-20', '2026-04-24', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @after INT, @lodging DECIMAL(19, 4);
    SELECT @after = nights_occupied, @lodging = lodging_revenue FROM analytics.kpi_monthly WHERE tenant_id = @a AND kpi_month = '2026-04-01';
    DECLARE @day INT = (SELECT nights_occupied FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date = '2026-04-21');
    EXEC tSQLt.AssertEquals 2, @before;
    EXEC tSQLt.AssertEquals 6, @after;
    EXEC tSQLt.AssertEquals 600.0000, @lodging;
    EXEC tSQLt.AssertEquals 1, @day;
END;
GO
