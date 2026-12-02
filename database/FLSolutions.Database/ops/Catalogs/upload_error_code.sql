CREATE TABLE [ops].[upload_error_code]
(
    [error_code]       VARCHAR(40)    NOT NULL,
    [name]             NVARCHAR(100)  NOT NULL,
    [default_message]  NVARCHAR(400)  NOT NULL,
    [suggested_action] NVARCHAR(400)  NULL,
    [is_upload_level]  BIT            NOT NULL,  -- 1 = rechaza la carga completa; 0 = error de una fila
    CONSTRAINT [pk_upload_error_code] PRIMARY KEY CLUSTERED ([error_code])
);
GO
