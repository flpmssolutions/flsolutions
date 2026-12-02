/*
  Spec: bi-report-currency. Conversion de los montos de Power BI a las monedas de reporte del cliente
  (Moneda 1 / Moneda 2) con la cotizacion oficial del dia de estadia o la de hoy.
  Usa monedas ficticias (XXA, XXB) o EUR para no chocar con las cotizaciones sinteticas de dev (USD/ARS).
*/
EXEC tSQLt.NewTestClass 'test_report_currency';
GO

CREATE PROCEDURE [test_report_currency].[test fn_fx_factor usa la cotizacion vigente, directa o inversa]
AS
BEGIN
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source, quality_status)
    VALUES ('XXA', 'XXB', 'official', '2026-01-01', 10, N'test', 'ok'),
           ('XXA', 'XXB', 'official', '2026-02-01', 20, N'test', 'ok'),
           ('XXA', 'XXB', 'official', '2026-03-01', 99, N'test', 'suspect'),
           ('XXA', 'XXB', 'mep',      '2026-02-01', 30, N'test', 'ok');

    DECLARE @direct DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXA', 'XXB', 'official', '2026-01-31'));
    DECLARE @later DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXA', 'XXB', 'official', '2026-03-15'));
    DECLARE @inverse DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXB', 'XXA', 'official', '2026-02-10'));
    DECLARE @mep DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXA', 'XXB', 'mep', '2026-02-10'));
    DECLARE @same DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXA', 'XXA', 'official', '2026-02-10'));
    DECLARE @before DECIMAL(28, 14) = (SELECT factor FROM analytics.fn_fx_factor('XXA', 'XXB', 'official', '2025-12-31'));

    EXEC tSQLt.AssertEquals 10, @direct;
    EXEC tSQLt.AssertEquals 20, @later;      -- la 'suspect' del 1/3 no se usa
    EXEC tSQLt.AssertEquals 0.05, @inverse;
    EXEC tSQLt.AssertEquals 30, @mep;
    EXEC tSQLt.AssertEquals 1, @same;
    EXEC tSQLt.AssertEquals NULL, @before;   -- sin cotizacion aplicable
END;
GO

CREATE PROCEDURE [test_report_currency].[test los KPIs se convierten con la cotizacion de cada noche y con la de hoy]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    UPDATE ops.tenant SET report_currency_2 = 'EUR' WHERE tenant_id = @a;

    -- EUR -> ARS (la vista usa la inversa para pasar de ARS a EUR). La de hoy es la ultima <= hoy; la futura no cuenta.
    DECLARE @today DATE = CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'Argentina Standard Time' AS DATE);
    INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source)
    VALUES ('EUR', 'ARS', 'official', '2026-04-01', 1000, N'test'),
           ('EUR', 'ARS', 'official', '2026-05-01', 1100, N'test'),
           ('EUR', 'ARS', 'mep',      '2026-04-01', 5000, N'test'),
           ('EUR', 'ARS', 'official', DATEADD(DAY, -1, @today), 2000, N'test'),
           ('EUR', 'ARS', 'official', DATEADD(DAY, 30, @today), 9999, N'test');

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'FX-1', N'TEST Unidad A', 'confirmed', '2026-04-02', '2026-04-04', @lodging = 200000, @commission = 20000;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'FX-2', N'TEST Unidad A', 'confirmed', '2026-05-10', '2026-05-11', @lodging = 110000;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @c1 CHAR(3), @c2 CHAR(3), @l1 DECIMAL(19, 4), @l2 DECIMAL(19, 4), @l1t DECIMAL(19, 4), @l2t DECIMAL(19, 4), @com2 DECIMAL(19, 4);
    SELECT @c1 = MAX(currency_1), @c2 = MAX(currency_2),
           @l1 = SUM(lodging_revenue_1), @l2 = SUM(lodging_revenue_2),
           @l1t = SUM(lodging_revenue_1_today), @l2t = SUM(lodging_revenue_2_today), @com2 = SUM(commission_amount_2)
    FROM bi.kpi_daily WHERE tenant_id = @a AND kpi_date >= '2026-04-01' AND kpi_date < '2026-06-01';

    EXEC tSQLt.AssertEquals 'ARS', @c1;
    EXEC tSQLt.AssertEquals 'EUR', @c2;
    EXEC tSQLt.AssertEquals 310000.0000, @l1;     -- moneda 1 = moneda de la propiedad: sin conversion
    EXEC tSQLt.AssertEquals 300.0000, @l2;        -- abril 200000 / 1000 + mayo 110000 / 1100
    EXEC tSQLt.AssertEquals 310000.0000, @l1t;
    EXEC tSQLt.AssertEquals 155.0000, @l2t;       -- todo a la cotizacion de hoy: 310000 / 2000
    EXEC tSQLt.AssertEquals 20.0000, @com2;

    DECLARE @ch2 DECIMAL(19, 4), @ch2t DECIMAL(19, 4);
    SELECT @ch2 = SUM(lodging_revenue_2), @ch2t = SUM(lodging_revenue_2_today)
    FROM bi.kpi_channel_daily WHERE tenant_id = @a AND kpi_date >= '2026-04-01' AND kpi_date < '2026-06-01';
    EXEC tSQLt.AssertEquals 300.0000, @ch2;
    EXEC tSQLt.AssertEquals 155.0000, @ch2t;

    DECLARE @rm2 DECIMAL(19, 4), @rm2t DECIMAL(19, 4), @rmc2 DECIMAL(19, 4);
    SELECT @rm2 = SUM(lodging_revenue_2), @rm2t = SUM(lodging_revenue_2_today), @rmc2 = SUM(commission_amount_2)
    FROM bi.reservation_monthly WHERE tenant_id = @a AND check_in_month = '2026-04-01';
    EXEC tSQLt.AssertEquals 200.0000, @rm2;
    EXEC tSQLt.AssertEquals 100.0000, @rm2t;
    EXEC tSQLt.AssertEquals 20.0000, @rmc2;
END;
GO

CREATE PROCEDURE [test_report_currency].[test report_currency lista Moneda 1 y Moneda 2 de cada cliente y Power BI la lee]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    SELECT currency_slot, currency_code INTO #actual FROM bi.report_currency WHERE tenant_id = @a;
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES (1, 'ARS'), (2, 'USD');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';

    EXEC [test_util].[create_role_users];
    DECLARE @n INT, @err NVARCHAR(4000);
    EXEC [test_util].[run_as] 'test_powerbi',
        N'SELECT @result = (SELECT COUNT(*) FROM bi.report_currency) + (SELECT COUNT(lodging_revenue_2_today) FROM bi.kpi_daily) + (SELECT COUNT(lodging_revenue_2) FROM bi.reservation_monthly) + (SELECT COUNT(lodging_revenue_2) FROM bi.kpi_channel_daily);',
        @n OUTPUT, NULL, @err OUTPUT;
    EXEC tSQLt.AssertEquals NULL, @err;
END;
GO

CREATE PROCEDURE [test_report_currency].[test Moneda 1 y Moneda 2 no pueden ser iguales]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%ck_tenant_report_currencies%';
    UPDATE ops.tenant SET report_currency_2 = 'ARS' WHERE tenant_id = @a;
END;
GO
