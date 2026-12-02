-- Referencia al usuario de Microsoft Entra External ID. No guarda credenciales.
-- Sin tenant_id: un usuario puede pertenecer a varios tenants (ver tenant_membership).
CREATE TABLE [ops].[user_account]
(
    [user_account_id]   INT IDENTITY (1, 1) NOT NULL,
    -- NULL mientras la persona fue invitada pero todavia no ingreso: se vincula por email en el primer ingreso.
    [entra_object_id]   UNIQUEIDENTIFIER NULL,
    [email]             NVARCHAR(320)    NOT NULL,
    [display_name]      NVARCHAR(200)    NULL,
    [status_code]       VARCHAR(20)      NOT NULL CONSTRAINT [df_user_account_status_code] DEFAULT ('active'),
    [last_login_at_utc] DATETIME2(3)     NULL,
    [created_at_utc]    DATETIME2(3)     NOT NULL CONSTRAINT [df_user_account_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc]    DATETIME2(3)     NOT NULL CONSTRAINT [df_user_account_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_user_account] PRIMARY KEY CLUSTERED ([user_account_id]),
    CONSTRAINT [uq_user_account_email] UNIQUE ([email]),
    CONSTRAINT [ck_user_account_status_code] CHECK ([status_code] = 'active' OR [status_code] = 'disabled')
);
GO
-- Unico solo entre las cuentas ya vinculadas: puede haber varias invitadas sin identidad de Entra.
CREATE UNIQUE NONCLUSTERED INDEX [uq_user_account_entra_object_id] ON [ops].[user_account] ([entra_object_id]) WHERE [entra_object_id] IS NOT NULL;
GO
