-- Plantillas de prompt versionadas (configuracion de plataforma, global).
CREATE TABLE [ops].[prompt_template]
(
    [prompt_template_id] INT IDENTITY (1, 1) NOT NULL,
    [template_key]       VARCHAR(60)    NOT NULL,
    [version_number]     INT            NOT NULL,
    [body]               NVARCHAR(MAX)  NOT NULL,
    [output_schema]      NVARCHAR(MAX)  NULL,  -- JSON Schema de la salida estructurada
    [is_active]          BIT            NOT NULL CONSTRAINT [df_prompt_template_is_active] DEFAULT (0),
    [created_at_utc]     DATETIME2(3)   NOT NULL CONSTRAINT [df_prompt_template_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_prompt_template] PRIMARY KEY CLUSTERED ([prompt_template_id]),
    CONSTRAINT [uq_prompt_template_key_version] UNIQUE ([template_key], [version_number]),
    CONSTRAINT [ck_prompt_template_output_schema_json] CHECK ([output_schema] IS NULL OR ISJSON([output_schema]) = 1)
);
GO
