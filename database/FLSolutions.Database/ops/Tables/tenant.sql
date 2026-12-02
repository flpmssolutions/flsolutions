CREATE TABLE [ops].[tenant]
(
    [tenant_id]      INT IDENTITY (1, 1) NOT NULL,
    [name]           NVARCHAR(200) NOT NULL,
    [country_code]   CHAR(2)       NOT NULL CONSTRAINT [df_tenant_country_code] DEFAULT ('AR'),
    [base_currency]  CHAR(3)       NOT NULL,
    [status_code]    VARCHAR(20)   NOT NULL CONSTRAINT [df_tenant_status_code] DEFAULT ('active'),
    [created_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_tenant_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_tenant_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    -- Monedas en las que el cliente puede ver sus montos en Power BI: "Moneda 1" (por defecto) y "Moneda 2".
    -- Columnas al final a proposito (agregarlas en el medio obliga a reconstruir una tabla con RLS).
    [report_currency_1] CHAR(3)    NOT NULL CONSTRAINT [df_tenant_report_currency_1] DEFAULT ('ARS'),
    [report_currency_2] CHAR(3)    NOT NULL CONSTRAINT [df_tenant_report_currency_2] DEFAULT ('USD'),
    CONSTRAINT [pk_tenant] PRIMARY KEY CLUSTERED ([tenant_id]),
    CONSTRAINT [ck_tenant_status_code] CHECK ([status_code] = 'active' OR [status_code] = 'inactive'),
    CONSTRAINT [ck_tenant_report_currencies] CHECK ([report_currency_1] <> [report_currency_2])
);
GO
