/*
  Una fila por reserva logica. Unica por (tenant, sistema de origen, ID de origen).
  Guarda por separado el estado informado por la fuente y el estado efectivo,
  que el sistema puede derivar por fechas (usp_reservation_refresh_effective_status).
*/
CREATE TABLE [analytics].[reservation]
(
    [reservation_id]                  INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                       INT            NOT NULL,
    [property_id]                     INT            NOT NULL,
    [unit_id]                         INT            NOT NULL,
    [source_system_code]              VARCHAR(30)    NOT NULL,
    [source_reservation_id]           NVARCHAR(100)  NOT NULL,
    [row_hash]                        BINARY(32)     NOT NULL,
    [booked_at_source]                DATETIME2(3)   NULL,
    [check_in]                        DATE           NOT NULL,
    [check_out]                       DATE           NOT NULL,
    [nights]                          AS (DATEDIFF(DAY, [check_in], [check_out])) PERSISTED,
    [currency]                        CHAR(3)        NOT NULL,
    [total_amount]                    DECIMAL(19, 4) NULL,
    [lodging_amount]                  DECIMAL(19, 4) NULL,
    [discount_amount]                 DECIMAL(19, 4) NULL,
    [tax_amount]                      DECIMAL(19, 4) NULL,
    [commission_amount]               DECIMAL(19, 4) NULL,
    [source_status_code]            VARCHAR(30)    NOT NULL,
    [effective_status_code]           VARCHAR(30)    NOT NULL,
    [effective_status_origin]         VARCHAR(10)    NOT NULL,
    [effective_status_changed_at_utc] DATETIME2(3)   NOT NULL CONSTRAINT [df_reservation_effective_status_changed_at_utc] DEFAULT (SYSUTCDATETIME()),
    -- Procedencia de la ultima actualizacion.
    [last_upload_id]                  INT            NOT NULL,
    [last_source_row_number]          INT            NOT NULL,
    [last_mapping_version_id]         INT            NULL,
    [last_imported_at_utc]            DATETIME2(3)   NOT NULL CONSTRAINT [df_reservation_last_imported_at_utc] DEFAULT (SYSUTCDATETIME()),
    [created_at_utc]                  DATETIME2(3)   NOT NULL CONSTRAINT [df_reservation_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc]                  DATETIME2(3)   NOT NULL CONSTRAINT [df_reservation_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    -- Los montos son siempre totales de la reserva. 1 = la fuente informo precio por noche
    -- (las noches no son estimadas); 0 = solo totales (las noches se reparten y se marcan estimadas).
    -- Al final de la tabla: agregar columnas en el medio obliga a DacFx a reconstruir la tabla,
    -- y eso esta bloqueado en tablas con RLS.
    [nightly_amounts_provided]        BIT            NOT NULL CONSTRAINT [df_reservation_nightly_amounts_provided] DEFAULT (0),
    CONSTRAINT [pk_reservation] PRIMARY KEY CLUSTERED ([reservation_id]),
    CONSTRAINT [uq_reservation_tenant_reservation] UNIQUE ([tenant_id], [reservation_id]),
    -- Permite que las noches garanticen la misma unidad y propiedad que su reserva.
    CONSTRAINT [uq_reservation_tenant_reservation_unit] UNIQUE ([tenant_id], [reservation_id], [property_id], [unit_id]),
    CONSTRAINT [uq_reservation_source] UNIQUE ([tenant_id], [source_system_code], [source_reservation_id]),
    CONSTRAINT [fk_reservation_unit] FOREIGN KEY ([tenant_id], [property_id], [unit_id]) REFERENCES [ops].[unit] ([tenant_id], [property_id], [unit_id]),
    CONSTRAINT [fk_reservation_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code]),
    CONSTRAINT [fk_reservation_source_status] FOREIGN KEY ([source_status_code]) REFERENCES [analytics].[reservation_status] ([status_code]),
    CONSTRAINT [fk_reservation_effective_status] FOREIGN KEY ([effective_status_code]) REFERENCES [analytics].[reservation_status] ([status_code]),
    CONSTRAINT [fk_reservation_last_upload] FOREIGN KEY ([tenant_id], [last_upload_id]) REFERENCES [ops].[upload_batch] ([tenant_id], [upload_id]),
    CONSTRAINT [fk_reservation_last_mapping_version] FOREIGN KEY ([tenant_id], [last_mapping_version_id]) REFERENCES [ops].[mapping_version] ([tenant_id], [mapping_version_id]),
    CONSTRAINT [ck_reservation_dates] CHECK ([check_out] > [check_in]),
    CONSTRAINT [ck_reservation_effective_status_origin] CHECK ([effective_status_origin] = 'file' OR [effective_status_origin] = 'system')
);
GO
CREATE NONCLUSTERED INDEX [ix_reservation_tenant_check_in] ON [analytics].[reservation] ([tenant_id], [check_in]) INCLUDE ([check_out], [effective_status_code], [property_id], [unit_id]);
GO
-- Soporta el proceso de estados: solo mira reservas todavia no terminales.
CREATE NONCLUSTERED INDEX [ix_reservation_tenant_open_status] ON [analytics].[reservation] ([tenant_id], [effective_status_code])
    INCLUDE ([property_id], [check_in], [check_out])
    WHERE [effective_status_code] IN ('confirmed', 'in_house');
GO
