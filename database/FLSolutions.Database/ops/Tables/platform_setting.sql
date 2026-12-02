-- Parametros globales de la plataforma (p. ej. guest_min_group_size).
CREATE TABLE [ops].[platform_setting]
(
    [setting_key]    VARCHAR(60)    NOT NULL,
    [setting_value]  NVARCHAR(400)  NOT NULL,
    [description]    NVARCHAR(400)  NULL,
    [updated_at_utc] DATETIME2(3)   NOT NULL CONSTRAINT [df_platform_setting_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_platform_setting] PRIMARY KEY CLUSTERED ([setting_key])
);
GO
