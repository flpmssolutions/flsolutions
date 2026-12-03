/*
  Audita toda alta o modificacion de suscripciones (spec tenant-isolation:
  "Acceso de administracion de plataforma").
*/
CREATE TRIGGER [ops].[tr_subscription_audit]
ON [ops].[subscription]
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
        CASE WHEN d.[subscription_id] IS NULL THEN 'subscription.created' ELSE 'subscription.updated' END,
        'subscription',
        CAST(i.[subscription_id] AS NVARCHAR(100)),
        (SELECT d.[status_code] AS [from_status], i.[status_code] AS [to_status],
                d.[plan_id] AS [from_plan_id], i.[plan_id] AS [to_plan_id],
                -- portal-admin (D6): tambien unidades contratadas, fin de la prueba y nota interna.
                d.[contracted_units] AS [from_contracted_units], i.[contracted_units] AS [to_contracted_units],
                d.[trial_ends_on] AS [from_trial_ends_on], i.[trial_ends_on] AS [to_trial_ends_on],
                d.[notes] AS [from_notes], i.[notes] AS [to_notes]
         FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES)
    FROM inserted AS i
    LEFT JOIN deleted AS d ON d.[subscription_id] = i.[subscription_id];
END;
GO
