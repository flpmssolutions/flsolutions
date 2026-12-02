-- Tipos de cambio diarios. Tabla GLOBAL: sin tenant_id y sin RLS. Solo el job la escribe.
CREATE TABLE [analytics].[fx_rate_daily]
(
    [fx_rate_daily_id] INT IDENTITY (1, 1) NOT NULL,
    [from_currency]    CHAR(3)        NOT NULL,
    [to_currency]      CHAR(3)        NOT NULL,
    [rate_type_code]   VARCHAR(20)    NOT NULL,
    [effective_date]   DATE           NOT NULL,
    [rate]             DECIMAL(19, 8) NOT NULL,
    [source]           NVARCHAR(100)  NOT NULL,
    [published_at]     DATETIME2(3)   NULL,
    [quality_status]   VARCHAR(20)    NOT NULL CONSTRAINT [df_fx_rate_daily_quality_status] DEFAULT ('ok'),
    [created_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_fx_rate_daily_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_fx_rate_daily] PRIMARY KEY CLUSTERED ([fx_rate_daily_id]),
    CONSTRAINT [uq_fx_rate_daily] UNIQUE ([from_currency], [to_currency], [rate_type_code], [effective_date]),
    CONSTRAINT [fk_fx_rate_daily_rate_type] FOREIGN KEY ([rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code]),
    CONSTRAINT [ck_fx_rate_daily_rate] CHECK ([rate] > 0),
    CONSTRAINT [ck_fx_rate_daily_currencies] CHECK ([from_currency] <> [to_currency]),
    CONSTRAINT [ck_fx_rate_daily_quality_status] CHECK ([quality_status] = 'ok' OR [quality_status] = 'estimated' OR [quality_status] = 'stale' OR [quality_status] = 'suspect')
);
GO
