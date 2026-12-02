/*
  Una fila por reserva x noche de estadia (check-in inclusivo, check-out exclusivo).
  Montos en moneda original y separados; la conversion se guarda aparte con la tasa usada.
*/
CREATE TABLE [analytics].[reservation_night]
(
    [reservation_night_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]            INT            NOT NULL,
    [reservation_id]       INT            NOT NULL,
    [property_id]          INT            NOT NULL,
    [unit_id]              INT            NOT NULL,
    [stay_date]            DATE           NOT NULL,
    [currency]             CHAR(3)        NOT NULL,
    [lodging_amount]       DECIMAL(19, 4) NOT NULL CONSTRAINT [df_reservation_night_lodging_amount] DEFAULT (0),
    [discount_amount]      DECIMAL(19, 4) NOT NULL CONSTRAINT [df_reservation_night_discount_amount] DEFAULT (0),
    [tax_amount]           DECIMAL(19, 4) NOT NULL CONSTRAINT [df_reservation_night_tax_amount] DEFAULT (0),
    [commission_amount]    DECIMAL(19, 4) NOT NULL CONSTRAINT [df_reservation_night_commission_amount] DEFAULT (0),
    [is_estimated]         BIT            NOT NULL CONSTRAINT [df_reservation_night_is_estimated] DEFAULT (0),
    [allocation_method]    VARCHAR(30)    NULL,   -- p. ej. 'uniform' cuando se reparte el total
    -- Conversion a moneda de reporte (rendimiento por noche: cotizacion de la fecha de estadia).
    [report_currency]      CHAR(3)        NULL,
    [fx_rate_type_code]    VARCHAR(20)    NULL,
    [fx_rate_used]         DECIMAL(19, 8) NULL,
    [fx_rate_date]         DATE           NULL,
    [created_at_utc]       DATETIME2(3)   NOT NULL CONSTRAINT [df_reservation_night_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_reservation_night] PRIMARY KEY CLUSTERED ([reservation_night_id]),
    CONSTRAINT [uq_reservation_night_reservation_date] UNIQUE ([tenant_id], [reservation_id], [stay_date]),
    CONSTRAINT [fk_reservation_night_reservation] FOREIGN KEY ([tenant_id], [reservation_id], [property_id], [unit_id])
        REFERENCES [analytics].[reservation] ([tenant_id], [reservation_id], [property_id], [unit_id]),
    CONSTRAINT [fk_reservation_night_unit] FOREIGN KEY ([tenant_id], [property_id], [unit_id]) REFERENCES [ops].[unit] ([tenant_id], [property_id], [unit_id]),
    CONSTRAINT [fk_reservation_night_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code]),
    CONSTRAINT [ck_reservation_night_estimated_method] CHECK ([is_estimated] = 0 OR [allocation_method] IS NOT NULL),
    CONSTRAINT [ck_reservation_night_fx] CHECK (([report_currency] IS NULL AND [fx_rate_used] IS NULL) OR ([report_currency] IS NOT NULL AND [fx_rate_used] IS NOT NULL AND [fx_rate_type_code] IS NOT NULL AND [fx_rate_date] IS NOT NULL))
);
GO
CREATE NONCLUSTERED INDEX [ix_reservation_night_tenant_stay_date] ON [analytics].[reservation_night] ([tenant_id], [stay_date])
    INCLUDE ([property_id], [unit_id], [reservation_id], [lodging_amount], [discount_amount], [tax_amount], [commission_amount], [is_estimated]);
GO
