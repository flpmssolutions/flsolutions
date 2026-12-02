CREATE TABLE [ops].[tenant_membership]
(
    [tenant_membership_id] INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]            INT          NOT NULL,
    [user_account_id]      INT          NOT NULL,
    [role_code]            VARCHAR(30)  NOT NULL,
    [status_code]          VARCHAR(20)  NOT NULL CONSTRAINT [df_tenant_membership_status_code] DEFAULT ('active'),
    [created_at_utc]       DATETIME2(3) NOT NULL CONSTRAINT [df_tenant_membership_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc]       DATETIME2(3) NOT NULL CONSTRAINT [df_tenant_membership_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_tenant_membership] PRIMARY KEY CLUSTERED ([tenant_membership_id]),
    CONSTRAINT [uq_tenant_membership_tenant_user] UNIQUE ([tenant_id], [user_account_id]),
    CONSTRAINT [fk_tenant_membership_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_tenant_membership_user] FOREIGN KEY ([user_account_id]) REFERENCES [ops].[user_account] ([user_account_id]),
    CONSTRAINT [fk_tenant_membership_role] FOREIGN KEY ([role_code]) REFERENCES [ops].[membership_role] ([role_code]),
    CONSTRAINT [ck_tenant_membership_status_code] CHECK ([status_code] = 'active' OR [status_code] = 'inactive')
);
GO
CREATE NONCLUSTERED INDEX [ix_tenant_membership_user] ON [ops].[tenant_membership] ([user_account_id]) INCLUDE ([tenant_id], [status_code]);
GO
