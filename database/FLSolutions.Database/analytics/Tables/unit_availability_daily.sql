-- Una fila por unidad x fecha; los bloqueos son estados (no hay unit_block en el MVP).
CREATE TABLE [analytics].[unit_availability_daily]
(
    [unit_availability_daily_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                  INT           NOT NULL,
    [property_id]                INT           NOT NULL,
    [unit_id]                    INT           NOT NULL,
    [calendar_date]              DATE          NOT NULL,
    [availability_status_code]   VARCHAR(30)   NOT NULL,
    [reservation_id]             INT           NULL,      -- reserva que ocupa la noche, si corresponde
    [status_source]              VARCHAR(10)   NOT NULL CONSTRAINT [df_unit_availability_daily_status_source] DEFAULT ('derived'),
    [updated_at_utc]             DATETIME2(3)  NOT NULL CONSTRAINT [df_unit_availability_daily_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_unit_availability_daily] PRIMARY KEY CLUSTERED ([unit_availability_daily_id]),
    CONSTRAINT [uq_unit_availability_daily_unit_date] UNIQUE ([tenant_id], [unit_id], [calendar_date]),
    CONSTRAINT [fk_unit_availability_daily_unit] FOREIGN KEY ([tenant_id], [property_id], [unit_id]) REFERENCES [ops].[unit] ([tenant_id], [property_id], [unit_id]),
    CONSTRAINT [fk_unit_availability_daily_status] FOREIGN KEY ([availability_status_code]) REFERENCES [analytics].[availability_status] ([status_code]),
    CONSTRAINT [fk_unit_availability_daily_reservation] FOREIGN KEY ([tenant_id], [reservation_id]) REFERENCES [analytics].[reservation] ([tenant_id], [reservation_id]),
    CONSTRAINT [ck_unit_availability_daily_status_source] CHECK ([status_source] = 'derived' OR [status_source] = 'file' OR [status_source] = 'manual')
);
GO
CREATE NONCLUSTERED INDEX [ix_unit_availability_daily_tenant_date] ON [analytics].[unit_availability_daily] ([tenant_id], [calendar_date])
    INCLUDE ([property_id], [unit_id], [availability_status_code]);
GO
