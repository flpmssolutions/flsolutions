-- KPIs mensuales por tenant x propiedad x canal. Sin disponibilidad (ver kpi_channel_daily).
CREATE TABLE [analytics].[kpi_channel_monthly]
(
    [kpi_channel_monthly_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]              INT            NOT NULL,
    [property_id]            INT            NOT NULL,
    [source_system_code]     VARCHAR(30)    NOT NULL,
    [kpi_month]              DATE           NOT NULL,
    [report_currency]        CHAR(3)        NOT NULL,
    [fx_rate_type_code]      VARCHAR(20)    NULL,
    [reservations_count]     INT            NOT NULL,
    [nights_sold]            INT            NOT NULL,
    [lodging_revenue]        DECIMAL(19, 4) NOT NULL,
    [commission_amount]      DECIMAL(19, 4) NOT NULL,
    [has_estimated_amounts]  BIT            NOT NULL,
    [calc_version]           VARCHAR(20)    NOT NULL,
    [calculated_at_utc]      DATETIME2(3)   NOT NULL CONSTRAINT [df_kpi_channel_monthly_calculated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_kpi_channel_monthly] PRIMARY KEY CLUSTERED ([kpi_channel_monthly_id]),
    CONSTRAINT [uq_kpi_channel_monthly] UNIQUE ([tenant_id], [property_id], [source_system_code], [kpi_month]),
    CONSTRAINT [fk_kpi_channel_monthly_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_kpi_channel_monthly_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code]),
    CONSTRAINT [fk_kpi_channel_monthly_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code]),
    CONSTRAINT [ck_kpi_channel_monthly_first_day] CHECK (DATEPART(DAY, [kpi_month]) = 1)
);
GO
CREATE NONCLUSTERED INDEX [ix_kpi_channel_monthly_tenant_month] ON [analytics].[kpi_channel_monthly] ([tenant_id], [kpi_month]) INCLUDE ([property_id], [source_system_code]);
GO
