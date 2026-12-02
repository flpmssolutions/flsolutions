-- Cada transicion de estado de una carga (la completa el trigger tr_upload_batch_status_history).
CREATE TABLE [ops].[upload_status_history]
(
    [upload_status_history_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                INT           NOT NULL,
    [upload_id]                INT           NOT NULL,
    [from_status_code]         VARCHAR(30)   NULL,
    [to_status_code]           VARCHAR(30)   NOT NULL,
    [actor_kind]               VARCHAR(20)   NOT NULL,
    [actor_user_account_id]    INT           NULL,
    [changed_at_utc]           DATETIME2(3)  NOT NULL CONSTRAINT [df_upload_status_history_changed_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_upload_status_history] PRIMARY KEY CLUSTERED ([upload_status_history_id]),
    CONSTRAINT [fk_upload_status_history_upload] FOREIGN KEY ([tenant_id], [upload_id]) REFERENCES [ops].[upload_batch] ([tenant_id], [upload_id]),
    CONSTRAINT [fk_upload_status_history_from] FOREIGN KEY ([from_status_code]) REFERENCES [ops].[upload_status] ([status_code]),
    CONSTRAINT [fk_upload_status_history_to] FOREIGN KEY ([to_status_code]) REFERENCES [ops].[upload_status] ([status_code]),
    CONSTRAINT [ck_upload_status_history_actor_kind] CHECK ([actor_kind] = 'user' OR [actor_kind] = 'system')
);
GO
CREATE NONCLUSTERED INDEX [ix_upload_status_history_upload] ON [ops].[upload_status_history] ([tenant_id], [upload_id]);
GO
