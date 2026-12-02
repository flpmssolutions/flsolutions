-- Errores por fila. El mensaje es "seguro": no incluye datos personales del archivo.
CREATE TABLE [ops].[upload_row_error]
(
    [upload_row_error_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]           INT            NOT NULL,
    [upload_id]           INT            NOT NULL,
    [source_row_number]   INT            NOT NULL,
    [column_name]         NVARCHAR(200)  NULL,
    [error_code]          VARCHAR(40)    NOT NULL,
    [message]             NVARCHAR(400)  NOT NULL,
    [suggested_action]    NVARCHAR(400)  NULL,
    [created_at_utc]      DATETIME2(3)   NOT NULL CONSTRAINT [df_upload_row_error_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_upload_row_error] PRIMARY KEY CLUSTERED ([upload_row_error_id]),
    CONSTRAINT [fk_upload_row_error_upload] FOREIGN KEY ([tenant_id], [upload_id]) REFERENCES [ops].[upload_batch] ([tenant_id], [upload_id]),
    CONSTRAINT [fk_upload_row_error_error_code] FOREIGN KEY ([error_code]) REFERENCES [ops].[upload_error_code] ([error_code])
);
GO
CREATE NONCLUSTERED INDEX [ix_upload_row_error_upload] ON [ops].[upload_row_error] ([tenant_id], [upload_id], [source_row_number]);
GO
