/* Spec: analytics-facts */
EXEC tSQLt.NewTestClass 'test_analytics_facts';
GO

CREATE PROCEDURE [test_analytics_facts].[test la misma noche de una reserva no se puede repetir]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount)
    VALUES (@a, @ra, @pa, @ua, '2030-01-10', 'ARS', 100);
    BEGIN TRY
        INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount)
        VALUES (@a, @ra, @pa, @ua, '2030-01-10', 'ARS', 100);
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 2627, @errno;
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test una noche debe ser de la misma unidad que su reserva]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @u2 INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.unit (tenant_id, property_id, name) VALUES (@a, @pa, N'Otra unidad');
    SET @u2 = SCOPE_IDENTITY();

    BEGIN TRY
        INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount)
        VALUES (@a, @ra, @pa, @u2, '2030-01-10', 'ARS', 100);
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno;
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test los montos por noche se guardan separados y en moneda original]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount, tax_amount)
    VALUES (@a, @ra, @pa, @ua, '2030-01-10', 'ARS', 100, 21);

    SELECT currency, lodging_amount, tax_amount, discount_amount, commission_amount INTO #actual
    FROM analytics.reservation_night WHERE reservation_id = @ra;
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES ('ARS', 100, 21, 0, 0);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test una noche estimada exige metodo de reparto]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount, is_estimated)
        VALUES (@a, @ra, @pa, @ua, '2030-01-10', 'ARS', 100, 1);
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;
    INSERT INTO analytics.reservation_night (tenant_id, reservation_id, property_id, unit_id, stay_date, currency, lodging_amount, is_estimated, allocation_method)
    VALUES (@a, @ra, @pa, @ua, '2030-01-11', 'ARS', 100, 1, 'uniform');

    EXEC tSQLt.AssertEquals 547, @errno, N'is_estimated = 1 sin allocation_method';
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test disponibilidad rechaza estado invalido y duplicado por unidad y dia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @e1 INT, @e2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code) VALUES (@a, @pa, @ua, '2030-02-01', 'closed');
    END TRY
    BEGIN CATCH SET @e1 = ERROR_NUMBER(); END CATCH;
    INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code) VALUES (@a, @pa, @ua, '2030-02-01', 'available');
    BEGIN TRY
        INSERT INTO analytics.unit_availability_daily (tenant_id, property_id, unit_id, calendar_date, availability_status_code) VALUES (@a, @pa, @ua, '2030-02-01', 'owner_block');
    END TRY
    BEGIN CATCH SET @e2 = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 547, @e1, N'Estado fuera del catalogo';
    EXEC tSQLt.AssertEquals 2627, @e2, N'Dos estados para la misma unidad y dia';
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test una propiedad nueva toma la politica de ocupacion por defecto]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    DECLARE @policy BIT = (SELECT exclude_owner_block_from_availability FROM ops.property WHERE property_id = @pa);
    EXEC tSQLt.AssertEquals 1, @policy;
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test cotizacion oficial y MEP del mismo dia conviven y no se duplican]
AS
BEGIN
    DECLARE @errno INT;
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
    VALUES ('USD', 'ARS', 'official', '1999-12-31', 1000, N'test'), ('USD', 'ARS', 'mep', '1999-12-31', 1150, N'test');
    BEGIN TRY
        INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
        VALUES ('USD', 'ARS', 'mep', '1999-12-31', 1160, N'test');
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    DECLARE @n INT = (SELECT COUNT(*) FROM analytics.fx_rate_daily WHERE effective_date = '1999-12-31');
    EXEC tSQLt.AssertEquals 2, @n;
    EXEC tSQLt.AssertEquals 2627, @errno;
END;
GO

CREATE PROCEDURE [test_analytics_facts].[test un KPI diario es unico por propiedad y dia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @insert NVARCHAR(MAX) = N'
        INSERT INTO analytics.kpi_daily (tenant_id, property_id, kpi_date, report_currency, nights_available, nights_occupied, nights_owner_block,
            nights_maintenance_block, nights_out_of_service, lodging_revenue, discount_amount, tax_amount, commission_amount, has_estimated_amounts,
            reservations_created, reservations_cancelled, completed_stays, completed_stay_nights, lead_time_days_sum, lead_time_reservations, calc_version)
        VALUES (@t, @p, ''2030-01-10'', ''ARS'', 1, 1, 0, 0, 0, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ''v1'');';

    EXEC sys.sp_executesql @insert, N'@t INT, @p INT', @a, @pa;
    BEGIN TRY
        EXEC sys.sp_executesql @insert, N'@t INT, @p INT', @a, @pa;
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 2627, @errno;
END;
GO
