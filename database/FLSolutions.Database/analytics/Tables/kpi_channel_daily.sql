/*
  KPIs diarios por tenant x propiedad x canal. Solo lo que depende del canal.
  A proposito NO tiene noches disponibles ni bloqueos: la disponibilidad es de la unidad,
  no del canal, y repetirla por canal permitiria sumarla dos veces.
*/
CREATE TABLE [analytics].[kpi_channel_daily]
(
    [kpi_channel_daily_id]  BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]             INT            NOT NULL,
    [property_id]           INT            NOT NULL,
    [source_system_code]    VARCHAR(30)    NOT NULL,
    [kpi_date]              DATE           NOT NULL,
    [report_currency]       CHAR(3)        NOT NULL,
    [fx_rate_type_code]     VARCHAR(20)    NULL,
    [reservations_count]    INT            NOT NULL,
    [nights_sold]           INT            NOT NULL,
    [lodging_revenue]       DECIMAL(19, 4) NOT NULL,
    [commission_amount]     DECIMAL(19, 4) NOT NULL,
    [has_estimated_amounts] BIT            NOT NULL,
    [calc_version]          VARCHAR(20)    NOT NULL,
    [calculated_at_utc]     DATETIME2(3)   NOT NULL CONSTRAINT [df_kpi_channel_daily_calculated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_kpi_channel_daily] PRIMARY KEY CLUSTERED ([kpi_channel_daily_id]),
    CONSTRAINT [uq_kpi_channel_daily] UNIQUE ([tenant_id], [property_id], [source_system_code], [kpi_date]),
    CONSTRAINT [fk_kpi_channel_daily_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_kpi_channel_daily_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code]),
    CONSTRAINT [fk_kpi_channel_daily_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code])
);
GO
CREATE NONCLUSTERED INDEX [ix_kpi_channel_daily_tenant_date] ON [analytics].[kpi_channel_daily] ([tenant_id], [kpi_date]) INCLUDE ([property_id], [source_system_code]);
GO
