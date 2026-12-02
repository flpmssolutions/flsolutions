/* Spec: tenant-isolation */
EXEC tSQLt.NewTestClass 'test_tenant_isolation';
GO

CREATE PROCEDURE [test_tenant_isolation].[SetUp]
AS
BEGIN
    EXEC [test_util].[create_role_users];
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el portal solo ve filas del tenant de la sesion]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @mine INT, @others INT, @err NVARCHAR(4000);

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM analytics.reservation;', @mine OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM analytics.reservation WHERE tenant_id <> CAST(SESSION_CONTEXT(N''tenant_id'') AS INT);', @others OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @mine, N'El tenant A tiene exactamente una reserva';
    EXEC tSQLt.AssertEquals 0, @others, N'No debe verse ninguna fila de otro tenant';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test una sesion sin tenant no ve filas de clientes]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @n INT;

    EXEC [test_util].[set_context];
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = (SELECT COUNT(*) FROM ops.tenant) + (SELECT COUNT(*) FROM ops.property) + (SELECT COUNT(*) FROM ops.unit) + (SELECT COUNT(*) FROM analytics.reservation) + (SELECT COUNT(*) FROM ops.upload_batch) + (SELECT COUNT(*) FROM ops.user_account);', @n OUTPUT;

    EXEC tSQLt.AssertEquals 0, @n;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test consultar por ID una reserva de otro tenant no devuelve filas]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @n INT, @sql NVARCHAR(400) = CONCAT(N'SELECT @result = COUNT(*) FROM analytics.reservation WHERE reservation_id = ', @rb, N';');

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', @sql, @n OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 0, @n;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test insertar con tenant_id de otro tenant falla]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @errno INT, @sql NVARCHAR(400) = CONCAT(N'INSERT INTO ops.property (tenant_id, name, currency) VALUES (', @b, N', N''Intrusa'', ''ARS'');');

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', @sql, NULL, @errno OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 33504, @errno, N'Debe fallar por el predicado de bloqueo del RLS';
    IF EXISTS (SELECT 1 FROM ops.property WHERE tenant_id = @b AND name = N'Intrusa')
        EXEC tSQLt.Fail N'La propiedad no debio insertarse';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test mover una fila a otro tenant falla]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @p2 INT, @errno INT, @sql NVARCHAR(400);
    INSERT INTO ops.property (tenant_id, name, currency) VALUES (@a, N'Sin hijos', 'ARS');
    SET @p2 = SCOPE_IDENTITY();
    SET @sql = CONCAT(N'UPDATE ops.property SET tenant_id = ', @b, N' WHERE property_id = ', @p2, N';');

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', @sql, NULL, @errno OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 33504, @errno;
    DECLARE @actual_91 SQL_VARIANT = (SELECT tenant_id FROM ops.property WHERE property_id = @p2);
    EXEC tSQLt.AssertEquals @a, @actual_91;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test borrar una fila de otro tenant no borra nada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @deleted INT, @err NVARCHAR(4000), @sql NVARCHAR(400) = CONCAT(N'DELETE FROM analytics.reservation WHERE reservation_id = ', @rb, N'; SET @result = @@ROWCOUNT;');

    -- El job tiene DELETE en analytics; aun asi no puede borrar filas de otro tenant.
    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_job', @sql, @deleted OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 0, @deleted;
    DECLARE @actual_109 SQL_VARIANT = (SELECT COUNT(*) FROM analytics.reservation WHERE reservation_id = @rb);
    EXEC tSQLt.AssertEquals 1, @actual_109;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test la FK compuesta impide referenciar una propiedad de otro tenant]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @errno INT;

    -- Como db_owner (sin RLS): la FK compuesta protege por si sola.
    BEGIN TRY
        INSERT INTO ops.unit (tenant_id, property_id, name) VALUES (@a, @pb, N'Cruzada');
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno, N'Debe fallar por violacion de clave foranea';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test sin tenant el usuario ve solo sus membresias]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @carla INT, @mine INT, @others INT;
    INSERT INTO ops.user_account (entra_object_id, email) VALUES (NEWID(), CONCAT(N'carla-', NEWID(), N'@test.invalid'));
    SET @carla = SCOPE_IDENTITY();
    INSERT INTO ops.tenant_membership (tenant_id, user_account_id, role_code) VALUES (@a, @carla, 'member'), (@b, @carla, 'member');

    EXEC [test_util].[set_context] @user_id = @carla;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM ops.tenant_membership;', @mine OUTPUT;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM ops.tenant_membership WHERE user_account_id <> CAST(SESSION_CONTEXT(N''user_id'') AS INT);', @others OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 2, @mine;
    EXEC tSQLt.AssertEquals 0, @others;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test desde un tenant solo se ven las cuentas con membresia en el]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @visible INT, @foreign INT;

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', N'SELECT @result = COUNT(*) FROM ops.user_account;', @visible OUTPUT;
    DECLARE @sql NVARCHAR(400) = CONCAT(N'SELECT @result = COUNT(*) FROM ops.user_account WHERE user_account_id = ', @usb, N';');
    EXEC [test_util].[run_as] 'test_portal', @sql, @foreign OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 1, @visible, N'Solo la cuenta miembro del tenant A';
    EXEC tSQLt.AssertEquals 0, @foreign;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el portal no puede alterar el esquema]
AS
BEGIN
    /*
      Se verifican los permisos efectivos del rol en lugar de ejecutar DDL: un DDL rechazado
      condena la transaccion del test. Aplica a los cuatro roles de aplicacion.
    */
    DECLARE @sql NVARCHAR(MAX) = N'SET @result =
          ISNULL(HAS_PERMS_BY_NAME(N''ops.property'', N''OBJECT'', N''ALTER''), 0)
        + ISNULL(HAS_PERMS_BY_NAME(N''bi.property'', N''OBJECT'', N''ALTER''), 0)
        + ISNULL(HAS_PERMS_BY_NAME(N''ops'', N''SCHEMA'', N''ALTER''), 0)
        + ISNULL(HAS_PERMS_BY_NAME(DB_NAME(), N''DATABASE'', N''CREATE TABLE''), 0)
        + ISNULL(HAS_PERMS_BY_NAME(DB_NAME(), N''DATABASE'', N''ALTER ANY SCHEMA''), 0)
        + ISNULL(HAS_PERMS_BY_NAME(DB_NAME(), N''DATABASE'', N''CONTROL''), 0)
        + ISNULL(IS_MEMBER(N''db_owner''), 0)
        + ISNULL(IS_MEMBER(N''db_ddladmin''), 0);';
    DECLARE @portal INT, @job INT, @powerbi INT, @admin INT;
    EXEC [test_util].[run_as] 'test_portal',  @sql, @portal OUTPUT;
    EXEC [test_util].[run_as] 'test_job',     @sql, @job OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', @sql, @powerbi OUTPUT;
    EXEC [test_util].[run_as] 'test_admin',   @sql, @admin OUTPUT;

    EXEC tSQLt.AssertEquals 0, @portal, N'app_portal no debe poder alterar el esquema';
    EXEC tSQLt.AssertEquals 0, @job, N'app_job no debe poder alterar el esquema';
    EXEC tSQLt.AssertEquals 0, @powerbi, N'powerbi_reader no debe poder alterar el esquema';
    EXEC tSQLt.AssertEquals 0, @admin, N'platform_admin no debe poder alterar el esquema';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test power bi no lee tablas pero si las vistas bi]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @e1 INT, @e2 INT, @e3 INT, @e4 INT, @n INT, @err NVARCHAR(4000);

    EXEC [test_util].[set_context];
    EXEC [test_util].[run_as] 'test_powerbi', N'SELECT @result = COUNT(*) FROM analytics.reservation;', NULL, @e1 OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'SELECT @result = COUNT(*) FROM analytics.guest_profile;', NULL, @e2 OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'SELECT @result = COUNT(*) FROM ops.user_account;', NULL, @e3 OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'SELECT @result = COUNT(*) FROM staging.reservation;', NULL, @e4 OUTPUT;
    DECLARE @sql NVARCHAR(400) = CONCAT(N'SELECT @result = COUNT(DISTINCT tenant_id) FROM bi.property WHERE tenant_id IN (', @a, N',', @b, N');');
    EXEC [test_util].[run_as] 'test_powerbi', @sql, @n OUTPUT, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals 229, @e1, N'analytics.reservation debe estar denegada';
    EXEC tSQLt.AssertEquals 229, @e2, N'analytics.guest_profile debe estar denegada';
    EXEC tSQLt.AssertEquals 229, @e3, N'ops.user_account debe estar denegada';
    EXEC tSQLt.AssertEquals 229, @e4, N'staging.reservation debe estar denegada';
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 2, @n, N'Las vistas bi muestran todos los tenants (el aislamiento lo hace el RLS de Power BI)';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el portal no puede escribir tipos de cambio]
AS
BEGIN
    DECLARE @errno INT;
    EXEC [test_util].[run_as] 'test_portal', N'INSERT INTO analytics.fx_rate_daily (from_currency, to_currency, rate_type_code, effective_date, rate, source) VALUES (''USD'', ''ARS'', ''official'', ''2000-01-01'', 1, N''x'');', NULL, @errno OUTPUT;
    EXEC tSQLt.AssertEquals 229, @errno;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el job con un tenant fijado solo modifica ese tenant]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @past_a INT, @past_b INT, @changed INT, @err NVARCHAR(4000);
    EXEC [test_util].[add_reservation] @a, @pa, @ua, @upa, N'TEST-A-PAST', '2026-03-01', '2026-03-05', 'confirmed', @past_a OUTPUT;
    EXEC [test_util].[add_reservation] @b, @pb, @ub, @upb, N'TEST-B-PAST', '2026-03-01', '2026-03-05', 'confirmed', @past_b OUTPUT;

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_job', N'EXEC analytics.usp_reservation_refresh_effective_status @as_of_utc = ''2026-03-10T15:00:00'', @reservations_changed = @result OUTPUT;', @changed OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @actual_230 SQL_VARIANT = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @past_a);
    EXEC tSQLt.AssertEquals 'completed', @actual_230;
    DECLARE @actual_231 SQL_VARIANT = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @past_b);
    EXEC tSQLt.AssertEquals 'confirmed', @actual_231, N'El tenant B no debe tocarse';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el admin cambia una suscripcion y queda auditado]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @err NVARCHAR(4000), @sql NVARCHAR(400) = CONCAT(N'UPDATE ops.subscription SET status_code = ''suspended'' WHERE tenant_id = ', @b, N';');

    EXEC [test_util].[set_context];
    EXEC [test_util].[run_as] 'test_admin', @sql, NULL, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @actual_246 SQL_VARIANT = (SELECT status_code FROM ops.subscription WHERE tenant_id = @b);
    EXEC tSQLt.AssertEquals 'suspended', @actual_246;
    IF NOT EXISTS (SELECT 1 FROM ops.audit_event
                   WHERE tenant_id = @b AND action = 'subscription.updated' AND actor_kind = 'platform_admin'
                     AND JSON_VALUE(details, '$.to_status') = 'suspended')
        EXEC tSQLt.Fail N'Falta el evento de auditoria del cambio de suscripcion';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el portal no puede cambiar suscripciones]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @errno INT;

    EXEC [test_util].[set_context] @tenant_id = @a;
    EXEC [test_util].[run_as] 'test_portal', N'UPDATE ops.subscription SET status_code = ''active'';', NULL, @errno OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 229, @errno;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test user_tenant deja de mostrar una membresia desactivada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @email NVARCHAR(320) = (SELECT email FROM ops.user_account WHERE user_account_id = @usa);

    DECLARE @actual_276 SQL_VARIANT = (SELECT COUNT(*) FROM bi.user_tenant WHERE email = @email AND tenant_id = @a);
    EXEC tSQLt.AssertEquals 1, @actual_276;
    UPDATE ops.tenant_membership SET status_code = 'inactive' WHERE tenant_id = @a AND user_account_id = @usa;
    DECLARE @actual_278 SQL_VARIANT = (SELECT COUNT(*) FROM bi.user_tenant WHERE email = @email AND tenant_id = @a);
    EXEC tSQLt.AssertEquals 0, @actual_278;
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el job lista solo tenant_id de los tenants activos]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    UPDATE ops.tenant SET status_code = 'inactive' WHERE tenant_id = @b;
    DECLARE @has_a INT, @has_b INT, @cols INT, @err NVARCHAR(4000);
    DECLARE @sql NVARCHAR(MAX) = CONCAT(N'
        DECLARE @t TABLE (tenant_id INT);
        INSERT INTO @t EXEC ops.usp_list_active_tenants;
        SELECT @result = (SELECT COUNT(*) FROM @t WHERE tenant_id = ', @a, N') * 10 + (SELECT COUNT(*) FROM @t WHERE tenant_id = ', @b, N');');

    -- Sin tenant fijado: el procedimiento (EXECUTE AS OWNER) igual ve todos los tenants.
    EXEC [test_util].[set_context];
    EXEC [test_util].[run_as] 'test_job', @sql, @has_a OUTPUT, NULL, @err OUTPUT;

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 10, @has_a, N'Debe listar A (activo) y no B (inactivo)';
END;
GO

CREATE PROCEDURE [test_tenant_isolation].[test el portal no puede ejecutar el proceso de cargas ni el calculo de KPIs]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    EXEC [test_util].[set_context] @tenant_id = @a;

    DECLARE @procs TABLE (sql NVARCHAR(400));
    INSERT INTO @procs VALUES
        (CONCAT(N'EXEC analytics.usp_upload_validate @upload_id = ', @upa, N';')),
        (CONCAT(N'EXEC analytics.usp_upload_import @upload_id = ', @upa, N';')),
        (N'EXEC analytics.usp_kpi_refresh @from_date = ''2030-01-01'', @to_date = ''2030-01-31'';'),
        (N'EXEC analytics.usp_reservation_rebuild_nights;'),   -- un parametro tabla omitido queda vacio
        (N'EXEC analytics.usp_unit_availability_rebuild;');

    DECLARE @sql NVARCHAR(400), @err_number INT, @denied INT = 0, @job_denied INT = 0;
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT sql FROM @procs;
    OPEN c;
    FETCH NEXT FROM c INTO @sql;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC [test_util].[run_as] 'test_portal', @sql, NULL, @err_number OUTPUT;
        IF @err_number = 229 SET @denied += 1;   -- permiso EXECUTE denegado
        SET @err_number = NULL;
        EXEC [test_util].[run_as] 'test_powerbi', @sql, NULL, @err_number OUTPUT;
        IF @err_number = 229 SET @denied += 1;
        FETCH NEXT FROM c INTO @sql;
    END;
    CLOSE c;
    DEALLOCATE c;

    -- El job si tiene permiso: el calculo de KPIs con un rango vacio no falla.
    SET @err_number = NULL;
    EXEC [test_util].[run_as] 'test_job', N'EXEC analytics.usp_kpi_refresh @from_date = ''2030-01-01'', @to_date = ''2030-01-31'';', NULL, @err_number OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals 10, @denied, N'Portal y Power BI deben tener EXECUTE denegado en los 5 procedimientos';
    EXEC tSQLt.AssertEquals NULL, @err_number, N'El job debe poder calcular KPIs';
END;
GO