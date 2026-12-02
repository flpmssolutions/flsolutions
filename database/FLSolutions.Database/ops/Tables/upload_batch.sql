CREATE TABLE [ops].[upload_batch]
(
    [upload_id]                   INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                   INT            NOT NULL,
    [source_system_code]          VARCHAR(30)    NOT NULL,
    [mapping_version_id]          INT            NULL,
    [uploaded_by_user_account_id] INT            NOT NULL,
    [file_name]                   NVARCHAR(260)  NOT NULL,
    [blob_path]                   NVARCHAR(1024) NOT NULL,  -- {tenant_id}/{upload_id}/...
    [file_hash]                   BINARY(32)     NOT NULL,  -- SHA-256
    [file_size_bytes]             BIGINT         NULL,
    [status_code]                 VARCHAR(30)    NOT NULL CONSTRAINT [df_upload_batch_status_code] DEFAULT ('pending'),
    [error_code]                  VARCHAR(40)    NULL,
    [rows_read]                   INT            NULL,
    [rows_accepted]               INT            NULL,
    [rows_rejected]               INT            NULL,
    [rows_duplicated]             INT            NULL,
    [created_at_utc]              DATETIME2(3)   NOT NULL CONSTRAINT [df_upload_batch_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [status_changed_at_utc]       DATETIME2(3)   NOT NULL CONSTRAINT [df_upload_batch_status_changed_at_utc] DEFAULT (SYSUTCDATETIME()),
    [completed_at_utc]            DATETIME2(3)   NULL,
    CONSTRAINT [pk_upload_batch] PRIMARY KEY CLUSTERED ([upload_id]),
    CONSTRAINT [uq_upload_batch_tenant_upload] UNIQUE ([tenant_id], [upload_id]),
    CONSTRAINT [fk_upload_batch_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_upload_batch_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code]),
    CONSTRAINT [fk_upload_batch_mapping_version] FOREIGN KEY ([tenant_id], [mapping_version_id]) REFERENCES [ops].[mapping_version] ([tenant_id], [mapping_version_id]),
    -- Quien sube el archivo debe ser miembro del tenant.
    CONSTRAINT [fk_upload_batch_uploaded_by] FOREIGN KEY ([tenant_id], [uploaded_by_user_account_id]) REFERENCES [ops].[tenant_membership] ([tenant_id], [user_account_id]),
    CONSTRAINT [fk_upload_batch_status] FOREIGN KEY ([status_code]) REFERENCES [ops].[upload_status] ([status_code]),
    CONSTRAINT [fk_upload_batch_error_code] FOREIGN KEY ([error_code]) REFERENCES [ops].[upload_error_code] ([error_code])
);
GO
CREATE NONCLUSTERED INDEX [ix_upload_batch_tenant_created] ON [ops].[upload_batch] ([tenant_id], [created_at_utc]) INCLUDE ([status_code]);
GO
