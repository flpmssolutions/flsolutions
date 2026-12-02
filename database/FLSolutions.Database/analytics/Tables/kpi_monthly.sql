-- KPIs mensuales por tenant x propiedad. kpi_month = primer dia del mes.
CREATE TABLE [analytics].[kpi_monthly]
(
    [kpi_monthly_id]             BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                  INT            NOT NULL,
    [property_id]                INT            NOT NULL,
    [kpi_month]                  DATE           NOT NULL,
    [report_currency]            CHAR(3)        NOT NULL,
    [fx_rate_type_code]          VARCHAR(20)    NULL,
    [nights_available]           INT            NOT NULL,
    [nights_occupied]            INT            NOT NULL,
    [nights_owner_block]         INT            NOT NULL,
    [nights_maintenance_block]   INT            NOT NULL,
    [nights_out_of_service]      INT            NOT NULL,
    [lodging_revenue]            DECIMAL(19, 4) NOT NULL,
    [discount_amount]            DECIMAL(19, 4) NOT NULL,
    [tax_amount]                 DECIMAL(19, 4) NOT NULL,
    [commission_amount]          DECIMAL(19, 4) NOT NULL,
    [has_estimated_amounts]      BIT            NOT NULL,
    [reservations_created]       INT            NOT NULL,
    [reservations_cancelled]     INT            NOT NULL,
    [completed_stays]            INT            NOT NULL,
    [completed_stay_nights]      INT            NOT NULL,
    [lead_time_days_sum]         BIGINT         NOT NULL,
    [lead_time_reservations]     INT            NOT NULL,
    [calc_version]               VARCHAR(20)    NOT NULL,
    [calculated_at_utc]          DATETIME2(3)   NOT NULL CONSTRAINT [df_kpi_monthly_calculated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_kpi_monthly] PRIMARY KEY CLUSTERED ([kpi_monthly_id]),
    CONSTRAINT [uq_kpi_monthly] UNIQUE ([tenant_id], [property_id], [kpi_month]),
    CONSTRAINT [fk_kpi_monthly_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_kpi_monthly_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code]),
    CONSTRAINT [ck_kpi_monthly_first_day] CHECK (DATEPART(DAY, [kpi_month]) = 1)
);
GO
CREATE NONCLUSTERED INDEX [ix_kpi_monthly_tenant_month] ON [analytics].[kpi_monthly] ([tenant_id], [kpi_month]) INCLUDE ([property_id]);
GO
