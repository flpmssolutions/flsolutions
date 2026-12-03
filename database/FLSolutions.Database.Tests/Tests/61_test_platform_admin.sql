/*
  Spec: platform-admin (administracion interna). Permisos del rol platform_admin para el alta de clientes,
  los ajustes y la auditoria de plataforma, y el detalle de la auditoria de suscripciones.
  Se impersona a test_admin / test_portal / test_job / test_powerbi con SQL dinamico (permisos reales).
*/
EXEC tSQLt.NewTestClass 'test_platform_admin';
GO

CREATE PROCEDURE [test_platform_admin].[test el admin agrega y lee la auditoria de plataforma]
AS
BEGIN
    DECLARE @err NVARCHAR(4000), @n INT;
    EXEC [test_util].[create_role_users];

    EXEC [test_util].[run_as] 'test_admin',
        N'INSERT INTO ops.platform_audit_event (action, resource_type, resource_id, details) VALUES (''setting.updated'', ''platform_setting'', ''test_key'', N''{"from":"1","to":"2"}'');
          SELECT @result = COUNT(*) FROM ops.platform_audit_event WHERE resource_id = ''test_key'';',
        @n OUTPUT, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @n;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test el portal el job y power bi no ven ni escriben la auditoria de plataforma]
AS
BEGIN
    DECLARE @portal_read NVARCHAR(4000), @job_read NVARCHAR(4000), @bi_read NVARCHAR(4000), @portal_write NVARCHAR(4000);
    EXEC [test_util].[create_role_users];

    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM ops.platform_audit_event;', NULL, NULL, @portal_read OUTPUT;
    EXEC [test_util].[run_as] 'test_job', N'SELECT @result = COUNT(*) FROM ops.platform_audit_event;', NULL, NULL, @job_read OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'SELECT @result = COUNT(*) FROM ops.platform_audit_event;', NULL, NULL, @bi_read OUTPUT;
    EXEC [test_util].[run_as] 'test_portal',
        N'INSERT INTO ops.platform_audit_event (action, resource_type) VALUES (''x'', ''y'');', NULL, NULL, @portal_write OUTPUT;

    EXEC tSQLt.AssertLike N'%permission%', @portal_read;
    EXEC tSQLt.AssertLike N'%permission%', @job_read;
    EXEC tSQLt.AssertLike N'%permission%', @bi_read;
    EXEC tSQLt.AssertLike N'%permission%', @portal_write;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test nadie modifica ni borra la auditoria de plataforma ni siquiera el dueno]
AS
BEGIN
    DECLARE @id BIGINT, @update_error NVARCHAR(4000), @delete_error NVARCHAR(4000);
    INSERT INTO ops.platform_audit_event (action, resource_type, resource_id) VALUES ('plan.created', 'subscription_plan', 'test');
    SET @id = SCOPE_IDENTITY();

    BEGIN TRY UPDATE ops.platform_audit_event SET action = 'otra' WHERE platform_audit_event_id = @id; END TRY
    BEGIN CATCH SET @update_error = ERROR_MESSAGE(); END CATCH;
    BEGIN TRY DELETE FROM ops.platform_audit_event WHERE platform_audit_event_id = @id; END TRY
    BEGIN CATCH SET @delete_error = ERROR_MESSAGE(); END CATCH;

    DECLARE @action VARCHAR(60) = (SELECT action FROM ops.platform_audit_event WHERE platform_audit_event_id = @id);
    EXEC tSQLt.AssertLike N'%no se puede modificar ni borrar%', @update_error;
    EXEC tSQLt.AssertLike N'%no se puede modificar ni borrar%', @delete_error;
    EXEC tSQLt.AssertEquals 'plan.created', @action;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test el admin crea la cuenta y la membresia del primer administrador]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @err NVARCHAR(4000), @n INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];

    DECLARE @sql NVARCHAR(MAX) = CONCAT(
        N'INSERT INTO ops.user_account (email, display_name) VALUES (N''nuevo-admin@test.invalid'', N''Nuevo'');
          INSERT INTO ops.tenant_membership (tenant_id, user_account_id, role_code) VALUES (', @a, N', SCOPE_IDENTITY(), ''admin'');
          SELECT @result = COUNT(*) FROM ops.tenant_membership AS m INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
          WHERE u.email = N''nuevo-admin@test.invalid'' AND m.tenant_id = ', @a, N';');
    EXEC [test_util].[run_as] 'test_admin', @sql, @n OUTPUT, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @n;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test el job no crea cuentas ni membresias]
AS
BEGIN
    DECLARE @err NVARCHAR(4000);
    EXEC [test_util].[create_role_users];
    EXEC [test_util].[run_as] 'test_job', N'INSERT INTO ops.user_account (email) VALUES (N''x@test.invalid'');', NULL, NULL, @err OUTPUT;
    EXEC tSQLt.AssertLike N'%permission%', @err;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test solo el admin cambia los ajustes de la plataforma]
AS
BEGIN
    DECLARE @admin NVARCHAR(4000), @portal NVARCHAR(4000), @job NVARCHAR(4000);
    EXEC [test_util].[create_role_users];
    DECLARE @sql NVARCHAR(400) = N'UPDATE ops.platform_setting SET setting_value = N''15'' WHERE setting_key = ''alert_days_without_upload'';';

    EXEC [test_util].[run_as] 'test_portal', @sql, NULL, NULL, @portal OUTPUT;
    EXEC [test_util].[run_as] 'test_job', @sql, NULL, NULL, @job OUTPUT;
    EXEC [test_util].[run_as] 'test_admin', @sql, NULL, NULL, @admin OUTPUT;

    DECLARE @value NVARCHAR(400) = (SELECT setting_value FROM ops.platform_setting WHERE setting_key = 'alert_days_without_upload');
    EXEC tSQLt.AssertLike N'%permission%', @portal;
    EXEC tSQLt.AssertLike N'%permission%', @job;
    EXEC tSQLt.AssertEquals NULL, @admin;
    EXEC tSQLt.AssertEquals N'15', @value;
END;
GO

CREATE PROCEDURE [test_platform_admin].[test el admin no tiene permiso de borrar en ninguna tabla de ops]
AS
BEGIN
    EXEC [test_util].[create_role_users];
    CREATE TABLE #deletable (table_name SYSNAME COLLATE DATABASE_DEFAULT NOT NULL);
    EXECUTE AS USER = 'test_admin';
    INSERT INTO #deletable (table_name)
    SELECT s.name + '.' + t.name
    FROM sys.tables AS t
    INNER JOIN sys.schemas AS s ON s.schema_id = t.schema_id
    WHERE s.name = 'ops' AND HAS_PERMS_BY_NAME(QUOTENAME(s.name) + '.' + QUOTENAME(t.name), 'OBJECT', 'DELETE') = 1;
    REVERT;

    EXEC tSQLt.AssertEmptyTable '#deletable';
END;
GO

CREATE PROCEDURE [test_platform_admin].[test la auditoria de suscripciones registra unidades fin de prueba y nota]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    UPDATE ops.subscription SET contracted_units = 3 WHERE tenant_id = @a;

    DECLARE @sql NVARCHAR(MAX) = CONCAT(
        N'UPDATE ops.subscription SET contracted_units = 5, trial_ends_on = ''2027-01-31'', notes = N''Piloto Bariloche'' WHERE tenant_id = ', @a, N';');
    EXEC [test_util].[run_as] 'test_admin', @sql, NULL, NULL, @err OUTPUT;

    DECLARE @details NVARCHAR(MAX), @kind VARCHAR(20);
    SELECT TOP (1) @details = details, @kind = actor_kind FROM ops.audit_event
    WHERE tenant_id = @a AND action = 'subscription.updated' ORDER BY audit_event_id DESC;
    DECLARE @from_units INT = JSON_VALUE(@details, '$.from_contracted_units');
    DECLARE @to_units INT = JSON_VALUE(@details, '$.to_contracted_units');
    DECLARE @trial NVARCHAR(20) = JSON_VALUE(@details, '$.to_trial_ends_on');
    DECLARE @notes NVARCHAR(500) = JSON_VALUE(@details, '$.to_notes');

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'platform_admin', @kind;
    EXEC tSQLt.AssertEquals 3, @from_units;
    EXEC tSQLt.AssertEquals 5, @to_units;
    EXEC tSQLt.AssertEquals N'2027-01-31', @trial;
    EXEC tSQLt.AssertEquals N'Piloto Bariloche', @notes;
END;
GO
