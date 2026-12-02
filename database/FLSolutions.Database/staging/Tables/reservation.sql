/*
  Zona de espera: filas ya mapeadas a columnas canonicas por el lector .NET,
  todavia no validadas ni integradas a analytics.
  Sin columnas de datos personales del huesped (nombre, documento, contacto).
*/
CREATE TABLE [staging].[reservation]
(
    [staging_reservation_id] BIGINT IDENTITY (1, 1) NOT NULL,
    [tenant_id]              INT            NOT NULL,
    [upload_id]              INT            NOT NULL,
    [source_row_number]      INT            NOT NULL,
    [row_hash]               BINARY(32)     NOT NULL,  -- huella tecnica de la fila (SHA-256)
    [validation_status]      VARCHAR(20)    NOT NULL CONSTRAINT [df_staging_reservation_validation_status] DEFAULT ('pending'),
    [source_system_code]     VARCHAR(30)    NOT NULL,
    [source_reservation_id]  NVARCHAR(100)  NULL,
    [source_unit_ref]        NVARCHAR(200)  NULL,      -- nombre/ID de la unidad o anuncio en la fuente
    [property_id]            INT            NULL,      -- resuelto durante la validacion
    [unit_id]                INT            NULL,      -- resuelto durante la validacion
    [source_status_raw]      NVARCHAR(100)  NULL,
    [status_code]            VARCHAR(30)    NULL,      -- estado traducido al catalogo
    [booked_at_source]       DATETIME2(3)   NULL,
    [check_in]               DATE           NULL,
    [check_out]              DATE           NULL,
    [adults]                 TINYINT        NULL,
    [children]               TINYINT        NULL,
    [guest_country_code]     CHAR(2)        NULL,
    [guest_origin_city]      NVARCHAR(100)  NULL,
    [age_band_code]          VARCHAR(10)    NULL,
    [currency]               CHAR(3)        NULL,
    [total_amount]           DECIMAL(19, 4) NULL,
    [lodging_amount]         DECIMAL(19, 4) NULL,
    [discount_amount]        DECIMAL(19, 4) NULL,
    [tax_amount]             DECIMAL(19, 4) NULL,
    [commission_amount]      DECIMAL(19, 4) NULL,
    -- 1 = lodging/discount/tax/commission vienen POR NOCHE (total_amount sigue siendo el total de la reserva).
    -- 0 o NULL = vienen como totales de la reserva y se reparten en partes iguales (noches estimadas).
    [nightly_rate_provided]  BIT            NULL,
    [created_at_utc]         DATETIME2(3)   NOT NULL CONSTRAINT [df_staging_reservation_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_staging_reservation] PRIMARY KEY CLUSTERED ([staging_reservation_id]),
    CONSTRAINT [uq_staging_reservation_upload_row] UNIQUE ([tenant_id], [upload_id], [source_row_number]),
    CONSTRAINT [fk_staging_reservation_upload] FOREIGN KEY ([tenant_id], [upload_id]) REFERENCES [ops].[upload_batch] ([tenant_id], [upload_id]),
    CONSTRAINT [fk_staging_reservation_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code]),
    CONSTRAINT [ck_staging_reservation_validation_status] CHECK ([validation_status] = 'pending' OR [validation_status] = 'valid' OR [validation_status] = 'invalid' OR [validation_status] = 'integrated')
);
GO
