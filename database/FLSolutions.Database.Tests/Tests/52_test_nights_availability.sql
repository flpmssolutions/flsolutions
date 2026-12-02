/*
  Spec: import-processing (noches, conversion, disponibilidad). Las reservas entran por el
  proceso real (staging -> validar -> importar como app_job) con fecha fija 2026-03-15.
  Tenant A: propiedad en ARS, unidad 'TEST Unidad A'. Tenant B: propiedad en USD, 'TEST Unidad B'.
*/
EXEC tSQLt.NewTestClass 'test_nights_availability';
GO

CREATE PROCEDURE [test_nights_availability].[test un total se reparte en partes iguales exacto al centavo]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13', @lodging = 100;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    SELECT n.stay_date, n.lodging_amount, n.is_estimated, n.allocation_method
    INTO #actual
    FROM analytics.reservation_night AS n
    INNER JOIN analytics.reservation AS r ON r.reservation_id = n.reservation_id
    WHERE r.tenant_id = @a AND r.source_reservation_id = N'N-1';

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('2026-04-10', 33.33, 1, 'uniform'), ('2026-04-11', 33.33, 1, 'uniform'), ('2026-04-12', 33.34, 1, 'uniform');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_nights_availability].[test montos por noche se copian sin marca de estimacion]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13',
         @lodging = 85000, @tax = 17850, @commission = 2550, @nightly = 1;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @nights INT, @wrong INT, @estimated INT, @reservation_lodging DECIMAL(19, 4);
    SELECT @nights = COUNT(*),
           @wrong = SUM(CASE WHEN n.lodging_amount <> 85000 OR n.tax_amount <> 17850 OR n.commission_amount <> 2550 THEN 1 ELSE 0 END),
           @estimated = SUM(CAST(n.is_estimated AS INT))
    FROM analytics.reservation_night AS n
    INNER JOIN analytics.reservation AS r ON r.reservation_id = n.reservation_id
    WHERE r.tenant_id = @a AND r.source_reservation_id = N'N-1';
    SELECT @reservation_lodging = lodging_amount FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'N-1';

    EXEC tSQLt.AssertEquals 3, @nights;
    EXEC tSQLt.AssertEquals 0, @wrong;
    EXEC tSQLt.AssertEquals 0, @estimated;
    EXEC tSQLt.AssertEquals 255000.0000, @reservation_lodging, N'La reserva guarda el total';
END;
GO

CREATE PROCEDURE [test_nights_availability].[test una reserva cancelada queda sin noches]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'cancelled', '2026-04-10', '2026-04-13', @lodging = 100;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'N-2', N'TEST Unidad A', 'no_show',   '2026-03-01', '2026-03-03', @lodging = 100;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @nights INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE tenant_id = @a);
    DECLARE @reservations INT = (SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id IN (N'N-1', N'N-2'));
    EXEC tSQLt.AssertEquals 0, @nights;
    EXEC tSQLt.AssertEquals 2, @reservations, N'Las reservas se guardan aunque no tengan noches';
END;
GO

CREATE PROCEDURE [test_nights_availability].[test una reserva en USD en propiedad ARS guarda la cotizacion oficial]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
    VALUES ('USD', 'ARS', 'official', '2026-03-09', 1000, N'test'), ('USD', 'ARS', 'mep', '2026-03-09', 1200, N'test');
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-12', @currency = 'USD', @lodging = 200;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @nights INT, @wrong INT;
    SELECT @nights = COUNT(*),
           @wrong = SUM(CASE WHEN n.currency = 'USD' AND n.lodging_amount = 100 AND n.report_currency = 'ARS' AND n.fx_rate_used = 1000
                              AND n.fx_rate_type_code = 'official' AND n.fx_rate_date = '2026-03-09' THEN 0 ELSE 1 END)
    FROM analytics.reservation_night AS n
    WHERE n.tenant_id = @a;
    EXEC tSQLt.AssertEquals 2, @nights;
    EXEC tSQLt.AssertEquals 0, @wrong;
END;
GO

CREATE PROCEDURE [test_nights_availability].[test la cotizacion inversa se usa cuando no hay directa]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
    VALUES ('USD', 'ARS', 'official', '2026-03-09', 1000, N'test');
    -- Tenant B: propiedad en USD, reserva en ARS.
    EXEC [test_util].[create_upload] @b, @usb, 'booking', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @b, @up, 1, N'N-1', N'TEST Unidad B', 'confirmed', '2026-03-10', '2026-03-11',
         @currency = 'ARS', @lodging = 50000, @source_system_code = 'booking';

    EXEC [test_util].[validate_and_import] @b, @up, '2026-03-15T15:00:00';

    DECLARE @rate DECIMAL(19, 8), @report CHAR(3);
    SELECT @rate = fx_rate_used, @report = report_currency FROM analytics.reservation_night WHERE tenant_id = @b;
    EXEC tSQLt.AssertEquals 0.00100000, @rate;
    EXEC tSQLt.AssertEquals 'USD', @report;
END;
GO

CREATE PROCEDURE [test_nights_availability].[test sin cotizacion la fila se rechaza]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-12', @currency = 'EUR', @lodging = 200;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND error_code = 'missing_fx_rate' AND column_name = N'currency');
    EXEC tSQLt.AssertEquals 1, @errors;
END;
GO

CREATE PROCEDURE [test_nights_availability].[test noches ocupadas y el resto disponible]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @reservation INT = (SELECT reservation_id FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'N-1');
    SELECT calendar_date, availability_status_code, reservation_id, status_source
    INTO #actual
    FROM analytics.unit_availability_daily
    WHERE tenant_id = @a AND unit_id = @ua AND calendar_date BETWEEN '2026-04-09' AND '2026-04-12';

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES
        ('2026-04-09', 'available', NULL, 'derived'),
        ('2026-04-10', 'occupied', @reservation, 'derived'),
        ('2026-04-11', 'occupied', @reservation, 'derived'),
        ('2026-04-12', 'available', NULL, 'derived');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_nights_availability].[test un bloqueo manual del propietario se preserva]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code, status_source)
    VALUES (@a, @pa, @ua, '2026-04-20', 'owner_block', 'manual');
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @status VARCHAR(30), @source VARCHAR(10), @rows INT;
    SELECT @status = availability_status_code, @source = status_source FROM analytics.unit_availability_daily
    WHERE tenant_id = @a AND unit_id = @ua AND calendar_date = '2026-04-20';
    SELECT @rows = COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua AND calendar_date = '2026-04-20';
    EXEC tSQLt.AssertEquals 'owner_block', @status;
    EXEC tSQLt.AssertEquals 'manual', @source;
    EXEC tSQLt.AssertEquals 1, @rows;
END;
GO

CREATE PROCEDURE [test_nights_availability].[test el calendario va del mes de la primera noche a 12 meses despues de hoy]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'N-1', N'TEST Unidad A', 'confirmed', '2026-01-20', '2026-01-22', @lodging = 100;

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @first DATE, @last DATE, @days INT, @expected_first DATE = '2026-01-01', @expected_last DATE = '2027-03-31';
    SELECT @first = MIN(calendar_date), @last = MAX(calendar_date), @days = COUNT(*)
    FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua;
    EXEC tSQLt.AssertEquals @expected_first, @first;
    EXEC tSQLt.AssertEquals @expected_last, @last;
    EXEC tSQLt.AssertEquals 455, @days, N'Un dia por fecha, sin huecos';
END;
GO
