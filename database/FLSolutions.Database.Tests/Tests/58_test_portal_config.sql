/*
  Spec: portal-config. Invitacion de usuarios y pedidos de recalculo.
*/
EXEC tSQLt.NewTestClass 'test_portal_config';
GO

CREATE PROCEDURE [test_portal_config].[test un administrador invita a un email nuevo y queda como miembro sin identidad de Entra]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    DECLARE @err NVARCHAR(4000), @new_id INT;

    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    EXEC [test_util].[run_as] 'test_portal',
        N'DECLARE @o VARCHAR(20); EXEC ops.usp_membership_invite @email = N''Nueva@Test.Invalid'', @display_name = N''Nueva'', @role_code = ''member'', @user_account_id = @result OUTPUT, @outcome = @o OUTPUT;',
        @new_id OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @email NVARCHAR(320), @entra UNIQUEIDENTIFIER, @role VARCHAR(30), @audits INT;
    SELECT @email = email, @entra = entra_object_id FROM ops.user_account WHERE user_account_id = @new_id;
    SELECT @role = role_code FROM ops.tenant_membership WHERE tenant_id = @a AND user_account_id = @new_id AND status_code = 'active';
    SELECT @audits = COUNT(*) FROM ops.audit_event WHERE tenant_id = @a AND action = 'membership.invited' AND actor_user_account_id = @usa;
    EXEC tSQLt.AssertEqualsString N'nueva@test.invalid', @email;
    EXEC tSQLt.AssertEquals NULL, @entra;
    EXEC tSQLt.AssertEqualsString 'member', @role;
    EXEC tSQLt.AssertEquals 1, @audits;
END;
GO

CREATE PROCEDURE [test_portal_config].[test invitar a un usuario de otro cliente reutiliza su cuenta sin tocar su otra membresia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    DECLARE @err NVARCHAR(4000), @id INT, @email_b NVARCHAR(320) = (SELECT email FROM ops.user_account WHERE user_account_id = @usb);
    DECLARE @sql NVARCHAR(MAX) = N'DECLARE @o VARCHAR(20); EXEC ops.usp_membership_invite @email = N''' + @email_b + N''', @role_code = ''member'', @user_account_id = @result OUTPUT, @outcome = @o OUTPUT;';

    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    EXEC [test_util].[run_as] 'test_portal', @sql, @id OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals @usb, @id;
    DECLARE @in_a INT = (SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @a AND user_account_id = @usb AND role_code = 'member');
    DECLARE @in_b INT = (SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @b AND user_account_id = @usb AND role_code = 'admin');
    EXEC tSQLt.AssertEquals 1, @in_a;
    EXEC tSQLt.AssertEquals 1, @in_b;
END;
GO

CREATE PROCEDURE [test_portal_config].[test un administrador de otro cliente no puede invitar a este]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    DECLARE @err NVARCHAR(4000), @id INT;

    -- Tenant A en la sesion, pero el usuario es el administrador del tenant B.
    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usb;
    EXEC [test_util].[run_as] 'test_portal',
        N'DECLARE @o VARCHAR(20); EXEC ops.usp_membership_invite @email = N''intruso@test.invalid'', @role_code = ''admin'', @user_account_id = @result OUTPUT, @outcome = @o OUTPUT;',
        @id OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    DECLARE @created INT = (SELECT COUNT(*) FROM ops.user_account WHERE email = N'intruso@test.invalid');
    IF @err IS NULL EXEC tSQLt.Fail 'La invitacion debio ser rechazada.';
    EXEC tSQLt.AssertEquals 0, @created;
END;
GO

CREATE PROCEDURE [test_portal_config].[test un miembro no puede invitar]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    UPDATE ops.tenant_membership SET role_code = 'member' WHERE tenant_id = @a AND user_account_id = @usa;
    DECLARE @err NVARCHAR(4000), @id INT;

    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    EXEC [test_util].[run_as] 'test_portal',
        N'DECLARE @o VARCHAR(20); EXEC ops.usp_membership_invite @email = N''otro@test.invalid'', @role_code = ''member'', @user_account_id = @result OUTPUT, @outcome = @o OUTPUT;',
        @id OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    IF @err IS NULL EXEC tSQLt.Fail 'Un miembro no deberia poder invitar.';
END;
GO

CREATE PROCEDURE [test_portal_config].[test invitar a un miembro inactivo lo reactiva con el rol pedido]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    DECLARE @email_b NVARCHAR(320) = (SELECT email FROM ops.user_account WHERE user_account_id = @usb);
    INSERT INTO ops.tenant_membership (tenant_id, user_account_id, role_code, status_code) VALUES (@a, @usb, 'member', 'inactive');
    DECLARE @err NVARCHAR(4000), @id INT;
    DECLARE @sql NVARCHAR(MAX) = N'DECLARE @o VARCHAR(20); EXEC ops.usp_membership_invite @email = N''' + @email_b + N''', @role_code = ''admin'', @user_account_id = @result OUTPUT, @outcome = @o OUTPUT;';

    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    EXEC [test_util].[run_as] 'test_portal', @sql, @id OUTPUT, NULL, @err OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @active_admin INT = (SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @a AND user_account_id = @usb AND role_code = 'admin' AND status_code = 'active');
    DECLARE @audits INT = (SELECT COUNT(*) FROM ops.audit_event WHERE tenant_id = @a AND action = 'membership.reactivated');
    EXEC tSQLt.AssertEquals 1, @active_admin;
    EXEC tSQLt.AssertEquals 1, @audits;
END;
GO

CREATE PROCEDURE [test_portal_config].[test puede haber varias cuentas invitadas sin identidad de Entra]
AS
BEGIN
    INSERT INTO ops.user_account (entra_object_id, email) VALUES (NULL, N'sin-entra-1@test.invalid'), (NULL, N'sin-entra-2@test.invalid');
    DECLARE @n INT = (SELECT COUNT(*) FROM ops.user_account WHERE email LIKE N'sin-entra-%@test.invalid');
    EXEC tSQLt.AssertEquals 2, @n;
END;
GO

CREATE PROCEDURE [test_portal_config].[test dos cuentas no pueden compartir la identidad de Entra]
AS
BEGIN
    DECLARE @oid UNIQUEIDENTIFIER = NEWID();
    INSERT INTO ops.user_account (entra_object_id, email) VALUES (@oid, N'entra-1@test.invalid');
    EXEC tSQLt.ExpectException;
    INSERT INTO ops.user_account (entra_object_id, email) VALUES (@oid, N'entra-2@test.invalid');
END;
GO

CREATE PROCEDURE [test_portal_config].[test el portal deja pedidos de recalculo solo en su tenant y el job los cierra]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    DECLARE @err_own NVARCHAR(4000), @err_other NVARCHAR(4000), @err_job NVARCHAR(4000), @n INT;
    DECLARE @own NVARCHAR(MAX) = N'INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (' + CAST(@a AS NVARCHAR(12)) + N', ' + CAST(@pa AS NVARCHAR(12)) + N', ''unit_status'');';
    DECLARE @other NVARCHAR(MAX) = N'INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (' + CAST(@b AS NVARCHAR(12)) + N', ' + CAST(@pb AS NVARCHAR(12)) + N', ''unit_status'');';

    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    EXEC [test_util].[run_as] 'test_portal', @own, @n OUTPUT, NULL, @err_own OUTPUT;
    EXEC [test_util].[run_as] 'test_portal', @other, @n OUTPUT, NULL, @err_other OUTPUT;
    EXEC [test_util].[run_as] 'test_job', N'UPDATE ops.recalc_request SET status_code = ''done'', processed_at_utc = SYSUTCDATETIME() WHERE status_code = ''pending'';', @n OUTPUT, NULL, @err_job OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertEquals NULL, @err_own;
    IF @err_other IS NULL EXEC tSQLt.Fail 'El portal pudo dejar un pedido de recalculo en otro tenant.';
    EXEC tSQLt.AssertEquals NULL, @err_job;
    DECLARE @done INT = (SELECT COUNT(*) FROM ops.recalc_request WHERE tenant_id = @a AND status_code = 'done');
    DECLARE @in_b INT = (SELECT COUNT(*) FROM ops.recalc_request WHERE tenant_id = @b);
    EXEC tSQLt.AssertEquals 1, @done;
    EXEC tSQLt.AssertEquals 0, @in_b;
END;
GO
