/*
  KPIs diarios por tenant x propiedad. Guarda numeradores y denominadores (no ratios),
  para que ocupacion, ADR, RevPAR, estadia promedio, lead time y cancelacion se recompongan
  en cualquier agregacion sin promediar promedios.
*/
CREATE TABLE [analytics].[kpi_daily]
(
    [kpi_daily_id]               BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                  INT            NOT NULL,
    [property_id]                INT            NOT NULL,
    [kpi_date]                   DATE           NOT NULL,
    [report_currency]            CHAR(3)        NOT NULL,
    [fx_rate_type_code]          VARCHAR(20)    NULL,
    -- Disponibilidad (unidad x noche)
    [nights_available]           INT            NOT NULL,
    [nights_occupied]            INT            NOT NULL,
    [nights_owner_block]         INT            NOT NULL,
    [nights_maintenance_block]   INT            NOT NULL,
    [nights_out_of_service]      INT            NOT NULL,
    -- Ingresos en moneda de reporte
    [lodging_revenue]            DECIMAL(19, 4) NOT NULL,
    [discount_amount]            DECIMAL(19, 4) NOT NULL,
    [tax_amount]                 DECIMAL(19, 4) NOT NULL,
    [commission_amount]          DECIMAL(19, 4) NOT NULL,
    [has_estimated_amounts]      BIT            NOT NULL,
    -- Numeradores / denominadores de reservas
    [reservations_created]       INT            NOT NULL,
    [reservations_cancelled]     INT            NOT NULL,
    [completed_stays]            INT            NOT NULL,
    [completed_stay_nights]      INT            NOT NULL,
    [lead_time_days_sum]         BIGINT         NOT NULL,
    [lead_time_reservations]     INT            NOT NULL,
    [calc_version]               VARCHAR(20)    NOT NULL,
    [calculated_at_utc]          DATETIME2(3)   NOT NULL CONSTRAINT [df_kpi_daily_calculated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_kpi_daily] PRIMARY KEY CLUSTERED ([kpi_daily_id]),
    CONSTRAINT [uq_kpi_daily] UNIQUE ([tenant_id], [property_id], [kpi_date]),
    CONSTRAINT [fk_kpi_daily_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_kpi_daily_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code])
);
GO
CREATE NONCLUSTERED INDEX [ix_kpi_daily_tenant_date] ON [analytics].[kpi_daily] ([tenant_id], [kpi_date]) INCLUDE ([property_id]);
GO
