/*
  Invita a una persona al tenant de la sesion (portal-config, D4).

  Hace falta un procedimiento porque el portal no puede ver cuentas de usuario de otros tenants (RLS):
  si el email ya existe como usuario de otro cliente, un INSERT directo chocaria con el indice unico
  y revelaria que ese email esta registrado. Corre como owner, asi que valida por su cuenta:
    - que haya tenant y usuario en la sesion, y
    - que quien invita sea administrador activo de ese tenant.

  Si el email no existe crea la cuenta (sin identidad de Entra: se vincula en el primer ingreso).
  Si ya era miembro inactivo lo reactiva con el rol pedido. Si ya era miembro activo no cambia nada.
  Deja un evento de auditoria. @outcome: 'invited' | 'reactivated' | 'already_member'.
*/
CREATE PROCEDURE [ops].[usp_membership_invite]
    @email        NVARCHAR(320),
    @display_name NVARCHAR(200) = NULL,
    @role_code    VARCHAR(30),
    @user_account_id INT = NULL OUTPUT,
    @outcome      VARCHAR(20) = NULL OUTPUT
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @tenant_id INT = CAST(SESSION_CONTEXT(N'tenant_id') AS INT);
    DECLARE @actor_id  INT = CAST(SESSION_CONTEXT(N'user_id') AS INT);
    SET @user_account_id = NULL;
    SET @outcome = NULL;
    SET @email = LOWER(LTRIM(RTRIM(@email)));
    SET @display_name = NULLIF(LTRIM(RTRIM(@display_name)), N'');

    IF @tenant_id IS NULL OR @actor_id IS NULL
    BEGIN
        RAISERROR(N'usp_membership_invite requiere tenant_id y user_id en SESSION_CONTEXT.', 16, 1);
        RETURN;
    END;

    IF NOT EXISTS (
        SELECT 1
        FROM [ops].[tenant_membership] AS m
        INNER JOIN [ops].[user_account] AS u ON u.[user_account_id] = m.[user_account_id]
        WHERE m.[tenant_id] = @tenant_id AND m.[user_account_id] = @actor_id
          AND m.[role_code] = 'admin' AND m.[status_code] = 'active' AND u.[status_code] = 'active')
    BEGIN
        RAISERROR(N'Solo un administrador activo del cliente puede invitar usuarios.', 16, 1);
        RETURN;
    END;

    IF @email IS NULL OR @email NOT LIKE N'_%@_%._%' OR @email LIKE N'% %'
    BEGIN
        RAISERROR(N'El email no es valido.', 16, 1);
        RETURN;
    END;

    IF NOT EXISTS (SELECT 1 FROM [ops].[membership_role] WHERE [role_code] = @role_code)
    BEGIN
        RAISERROR(N'El rol no existe.', 16, 1);
        RETURN;
    END;

    DECLARE @own_tran BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    IF @own_tran = 1 BEGIN TRANSACTION; ELSE SAVE TRANSACTION [membership_invite];

    BEGIN TRY
        SELECT @user_account_id = [user_account_id]
        FROM [ops].[user_account] WITH (UPDLOCK, HOLDLOCK)
        WHERE [email] = @email;

        IF @user_account_id IS NULL
        BEGIN
            INSERT INTO [ops].[user_account] ([entra_object_id], [email], [display_name])
            VALUES (NULL, @email, @display_name);
            SET @user_account_id = SCOPE_IDENTITY();
        END;

        DECLARE @current_status VARCHAR(20);
        SELECT @current_status = [status_code]
        FROM [ops].[tenant_membership]
        WHERE [tenant_id] = @tenant_id AND [user_account_id] = @user_account_id;

        IF @current_status IS NULL
        BEGIN
            INSERT INTO [ops].[tenant_membership] ([tenant_id], [user_account_id], [role_code])
            VALUES (@tenant_id, @user_account_id, @role_code);
            SET @outcome = 'invited';
        END
        ELSE IF @current_status = 'inactive'
        BEGIN
            UPDATE [ops].[tenant_membership]
            SET [status_code] = 'active', [role_code] = @role_code, [updated_at_utc] = SYSUTCDATETIME()
            WHERE [tenant_id] = @tenant_id AND [user_account_id] = @user_account_id;
            SET @outcome = 'reactivated';
        END
        ELSE
            SET @outcome = 'already_member';

        IF @outcome <> 'already_member'
            INSERT INTO [ops].[audit_event]
                ([tenant_id], [actor_kind], [actor_user_account_id], [action], [resource_type], [resource_id], [details])
            VALUES
                (@tenant_id, 'user', @actor_id, CONCAT('membership.', @outcome), 'tenant_membership',
                 CAST(@user_account_id AS NVARCHAR(100)),
                 (SELECT @role_code AS [role] FOR JSON PATH, WITHOUT_ARRAY_WRAPPER));

        IF @own_tran = 1 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        DECLARE @message NVARCHAR(2048) = ERROR_MESSAGE();
        IF @own_tran = 1
        BEGIN
            IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        END
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION [membership_invite];
        SET @user_account_id = NULL;
        SET @outcome = NULL;
        RAISERROR(N'No se pudo invitar al usuario: %s', 16, 1, @message);
        RETURN;
    END CATCH;
END;
GO
