-- Resumen generado por IA: se guarda texto, version del prompt y fecha (v2 sec. 12).
CREATE TABLE [ops].[ai_summary]
(
    [ai_summary_id]      BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]          INT            NOT NULL,
    [property_id]        INT            NULL,
    [period_start]       DATE           NOT NULL,
    [period_end]         DATE           NOT NULL,
    [prompt_template_id] INT            NOT NULL,
    [model_name]         VARCHAR(100)   NOT NULL,
    [input_payload]      NVARCHAR(MAX)  NOT NULL,  -- JSON con los agregados enviados
    [summary_text]       NVARCHAR(MAX)  NOT NULL,
    [numbers_validated]  BIT            NOT NULL,  -- 1 = los numeros citados coinciden con input_payload
    [generated_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_ai_summary_generated_at_utc] DEFAULT (SYSUTCDATETIME()),
    [emailed_at_utc]     DATETIME2(3)   NULL,
    CONSTRAINT [pk_ai_summary] PRIMARY KEY CLUSTERED ([ai_summary_id]),
    CONSTRAINT [fk_ai_summary_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_ai_summary_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_ai_summary_prompt_template] FOREIGN KEY ([prompt_template_id]) REFERENCES [ops].[prompt_template] ([prompt_template_id]),
    CONSTRAINT [ck_ai_summary_period] CHECK ([period_end] >= [period_start]),
    CONSTRAINT [ck_ai_summary_input_payload_json] CHECK (ISJSON([input_payload]) = 1)
);
GO
CREATE NONCLUSTERED INDEX [ix_ai_summary_tenant_generated] ON [ops].[ai_summary] ([tenant_id], [generated_at_utc]);
GO
