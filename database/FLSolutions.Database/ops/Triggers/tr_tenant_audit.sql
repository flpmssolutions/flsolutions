/*
  Audita toda alta o modificacion de tenants (spec tenant-isolation:
  "Acceso de administracion de plataforma").
*/
CREATE TRIGGER [ops].[tr_tenant_audit]
ON [ops].[tenant]
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @actor_user_account_id INT = CAST(SESSION_CONTEXT(N'user_id') AS INT);
    DECLARE @actor_kind VARCHAR(20) =
        CASE
            WHEN IS_MEMBER(N'platform_admin') = 1 THEN 'platform_admin'
            WHEN @actor_user_account_id IS NOT NULL THEN 'user'
            ELSE 'system'
        END;

    INSERT INTO [ops].[audit_event]
        ([tenant_id], [actor_kind], [actor_user_account_id], [action], [resource_type], [resource_id], [details])
    SELECT
        i.[tenant_id],
        @actor_kind,
        @actor_user_account_id,
        CASE WHEN d.[tenant_id] IS NULL THEN 'tenant.created' ELSE 'tenant.updated' END,
        'tenant',
        CAST(i.[tenant_id] AS NVARCHAR(100)),
        (SELECT d.[status_code] AS [from_status], i.[status_code] AS [to_status]
         FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES)
    FROM inserted AS i
    LEFT JOIN deleted AS d ON d.[tenant_id] = i.[tenant_id];
END;
GO
