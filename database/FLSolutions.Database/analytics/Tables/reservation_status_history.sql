-- Cada cambio de estado efectivo de una reserva, venga de un archivo o del sistema.
CREATE TABLE [analytics].[reservation_status_history]
(
    [reservation_status_history_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                     INT           NOT NULL,
    [reservation_id]                INT           NOT NULL,
    [from_status_code]              VARCHAR(30)   NULL,
    [to_status_code]                VARCHAR(30)   NOT NULL,
    [origin]                        VARCHAR(10)   NOT NULL,
    [source_changed_at]             DATETIME2(3)  NULL,      -- timestamp de cambio informado por la fuente, si existe
    [recorded_at_utc]               DATETIME2(3)  NOT NULL CONSTRAINT [df_reservation_status_history_recorded_at_utc] DEFAULT (SYSUTCDATETIME()),
    [upload_id]                     INT           NULL,
    CONSTRAINT [pk_reservation_status_history] PRIMARY KEY CLUSTERED ([reservation_status_history_id]),
    CONSTRAINT [fk_reservation_status_history_reservation] FOREIGN KEY ([tenant_id], [reservation_id]) REFERENCES [analytics].[reservation] ([tenant_id], [reservation_id]),
    CONSTRAINT [fk_reservation_status_history_upload] FOREIGN KEY ([tenant_id], [upload_id]) REFERENCES [ops].[upload_batch] ([tenant_id], [upload_id]),
    CONSTRAINT [fk_reservation_status_history_from] FOREIGN KEY ([from_status_code]) REFERENCES [analytics].[reservation_status] ([status_code]),
    CONSTRAINT [fk_reservation_status_history_to] FOREIGN KEY ([to_status_code]) REFERENCES [analytics].[reservation_status] ([status_code]),
    CONSTRAINT [ck_reservation_status_history_origin] CHECK ([origin] = 'file' OR [origin] = 'system'),
    -- Un cambio automatico nunca tiene carga asociada; uno de archivo siempre la tiene.
    CONSTRAINT [ck_reservation_status_history_upload] CHECK (([origin] = 'system' AND [upload_id] IS NULL) OR ([origin] = 'file' AND [upload_id] IS NOT NULL))
);
GO
CREATE NONCLUSTERED INDEX [ix_reservation_status_history_reservation] ON [analytics].[reservation_status_history] ([tenant_id], [reservation_id], [recorded_at_utc]);
GO
