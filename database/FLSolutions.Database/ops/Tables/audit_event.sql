-- Acciones sensibles: actor, tenant, accion, recurso, fecha y resultado.
CREATE TABLE [ops].[audit_event]
(
    [audit_event_id]        BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]             INT            NOT NULL,
    [actor_kind]            VARCHAR(20)    NOT NULL,
    [actor_user_account_id] INT            NULL,
    [actor_login]           NVARCHAR(128)  NOT NULL CONSTRAINT [df_audit_event_actor_login] DEFAULT (ORIGINAL_LOGIN()),
    [action]                VARCHAR(60)    NOT NULL,
    [resource_type]         VARCHAR(60)    NOT NULL,
    [resource_id]           NVARCHAR(100)  NULL,
    [result]                VARCHAR(10)    NOT NULL CONSTRAINT [df_audit_event_result] DEFAULT ('success'),
    [reason]                NVARCHAR(400)  NULL,
    [details]               NVARCHAR(MAX)  NULL,  -- JSON
    [occurred_at_utc]       DATETIME2(3)   NOT NULL CONSTRAINT [df_audit_event_occurred_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_audit_event] PRIMARY KEY CLUSTERED ([audit_event_id]),
    CONSTRAINT [fk_audit_event_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [ck_audit_event_actor_kind] CHECK ([actor_kind] = 'user' OR [actor_kind] = 'system' OR [actor_kind] = 'platform_admin' OR [actor_kind] = 'support'),
    CONSTRAINT [ck_audit_event_result] CHECK ([result] = 'success' OR [result] = 'failure'),
    CONSTRAINT [ck_audit_event_details_json] CHECK ([details] IS NULL OR ISJSON([details]) = 1)
);
GO
CREATE NONCLUSTERED INDEX [ix_audit_event_tenant_occurred] ON [ops].[audit_event] ([tenant_id], [occurred_at_utc]);
GO
