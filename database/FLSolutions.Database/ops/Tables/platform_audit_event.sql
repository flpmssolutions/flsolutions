/*
  Auditoria de plataforma (portal-admin, D8): acciones de administracion que no pertenecen a ningun cliente,
  como cambios de ajustes de la plataforma y de planes. Tabla global (sin tenant_id ni RLS), igual que
  ops.platform_setting. Solo se agregan filas (ver tr_platform_audit_event_append_only).
  Las acciones sobre un cliente siguen yendo a ops.audit_event.
*/
CREATE TABLE [ops].[platform_audit_event]
(
    [platform_audit_event_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [actor_user_account_id]   INT            NULL,
    [actor_login]             NVARCHAR(128)  NOT NULL CONSTRAINT [df_platform_audit_event_actor_login] DEFAULT (ORIGINAL_LOGIN()),
    [action]                  VARCHAR(60)    NOT NULL,
    [resource_type]           VARCHAR(60)    NOT NULL,
    [resource_id]             NVARCHAR(100)  NULL,
    [details]                 NVARCHAR(MAX)  NULL,  -- JSON
    [occurred_at_utc]         DATETIME2(3)   NOT NULL CONSTRAINT [df_platform_audit_event_occurred_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_platform_audit_event] PRIMARY KEY CLUSTERED ([platform_audit_event_id]),
    CONSTRAINT [fk_platform_audit_event_actor] FOREIGN KEY ([actor_user_account_id]) REFERENCES [ops].[user_account] ([user_account_id]),
    CONSTRAINT [ck_platform_audit_event_details_json] CHECK ([details] IS NULL OR ISJSON([details]) = 1)
);
GO
CREATE NONCLUSTERED INDEX [ix_platform_audit_event_resource] ON [ops].[platform_audit_event] ([resource_type], [occurred_at_utc]);
GO
