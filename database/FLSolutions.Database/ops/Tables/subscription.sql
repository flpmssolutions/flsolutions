-- Suscripcion vigente de cada tenant. Solo platform_admin la modifica; cada cambio se audita (trigger).
CREATE TABLE [ops].[subscription]
(
    [subscription_id]  INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]        INT            NOT NULL,
    [plan_id]          INT            NOT NULL,
    [status_code]      VARCHAR(30)    NOT NULL,
    [contracted_units] INT            NULL,
    [started_on]       DATE           NOT NULL,
    [trial_ends_on]    DATE           NULL,
    [suspended_at_utc] DATETIME2(3)   NULL,
    [notes]            NVARCHAR(500)  NULL,
    [created_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_subscription_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_subscription_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_subscription] PRIMARY KEY CLUSTERED ([subscription_id]),
    CONSTRAINT [uq_subscription_tenant] UNIQUE ([tenant_id]),
    CONSTRAINT [fk_subscription_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_subscription_subscription_plan] FOREIGN KEY ([plan_id]) REFERENCES [ops].[subscription_plan] ([plan_id]),
    CONSTRAINT [fk_subscription_status] FOREIGN KEY ([status_code]) REFERENCES [ops].[subscription_status] ([status_code])
);
GO
