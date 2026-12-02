-- Fuentes de datos soportadas (catalogo global).
CREATE TABLE [ops].[source_system]
(
    [source_system_code] VARCHAR(30)   NOT NULL,
    [name]               NVARCHAR(100) NOT NULL,
    [source_kind]        VARCHAR(20)   NOT NULL,
    [connector_version]  VARCHAR(20)   NULL,
    [is_active]          BIT           NOT NULL CONSTRAINT [df_source_system_is_active] DEFAULT (1),
    CONSTRAINT [pk_source_system] PRIMARY KEY CLUSTERED ([source_system_code]),
    CONSTRAINT [ck_source_system_kind] CHECK ([source_kind] = 'channel' OR [source_kind] = 'pms' OR [source_kind] = 'spreadsheet' OR [source_kind] = 'other')
);
GO
