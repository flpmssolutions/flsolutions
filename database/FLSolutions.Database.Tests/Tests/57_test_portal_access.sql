/*
  Spec: portal-access (portal-foundation). Lo que el portal necesita de la base para el inicio:
  leer los KPIs por la vista de Power BI sin perder el aislamiento, y los ajustes de plataforma.
*/
EXEC tSQLt.NewTestClass 'test_portal_access';
GO

CREATE PROCEDURE [test_portal_access].[add_kpi_day]
    @tenant_id INT
AS
BEGIN
    INSERT INTO [analytics].[kpi_daily] ([tenant_id], [property_id], [kpi_date], [report_currency], [nights_available], [nights_occupied],
        [nights_owner_block], [nights_maintenance_block], [nights_out_of_service], [lodging_revenue], [discount_amount], [tax_amount],
        [commission_amount], [has_estimated_amounts], [reservations_created], [reservations_cancelled], [completed_stays],
        [completed_stay_nights], [lead_time_days_sum], [lead_time_reservations], [calc_version])
    SELECT p.[tenant_id], p.[property_id], '2031-04-01', p.[currency], 1, 1, 0, 0, 0, 100, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 'test'
    FROM [ops].[property] AS p
    WHERE p.[tenant_id] = @tenant_id;
END;
GO

CREATE PROCEDURE [test_portal_access].[test el portal lee bi.kpi_daily solo de su tenant]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    EXEC [test_portal_access].[add_kpi_day] @a;
    EXEC [test_portal_access].[add_kpi_day] @b;
    DECLARE @mine INT, @others INT, @err NVARCHAR(4000);

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM bi.kpi_daily WHERE calc_version = ''test'';', @mine OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM bi.kpi_daily WHERE tenant_id <> CAST(SESSION_CONTEXT(N''tenant_id'') AS INT);', @others OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @mine;
    EXEC tSQLt.AssertEquals 0, @others;
END;
GO

CREATE PROCEDURE [test_portal_access].[test el portal sin tenant en la sesion no ve KPIs]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    EXEC [test_portal_access].[add_kpi_day] @a;
    DECLARE @n INT, @err NVARCHAR(4000);

    EXEC [test_util].[set_context];
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM bi.kpi_daily;', @n OUTPUT, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 0, @n;
END;
GO

CREATE PROCEDURE [test_portal_access].[test el portal no lee las demas vistas de bi]
AS
BEGIN
    EXEC [test_util].[create_role_users];
    DECLARE @n INT, @err NVARCHAR(4000);

    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM bi.user_tenant;', @n OUTPUT, NULL, @err OUTPUT;

    IF @err IS NULL
        EXEC tSQLt.Fail 'El portal pudo leer bi.user_tenant (emails de todos los clientes).';
END;
GO

CREATE PROCEDURE [test_portal_access].[test existen los ajustes del inicio del portal]
AS
BEGIN
    DECLARE @n INT;
    SELECT @n = COUNT(*)
    FROM [ops].[platform_setting]
    WHERE [setting_key] IN ('powerbi_report_url', 'alert_days_without_upload', 'alert_estimated_nights_pct', 'alert_unit_idle_days');
    EXEC tSQLt.AssertEquals 4, @n;
END;
GO
