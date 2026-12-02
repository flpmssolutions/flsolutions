/*
  Atributos minimos del huesped, uno por reserva. Todos opcionales.
  Prohibido: nombre, documento, telefono, email, direccion, edad exacta o fecha de nacimiento.
*/
CREATE TABLE [analytics].[guest_profile]
(
    [guest_profile_id] INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]        INT            NOT NULL,
    [reservation_id]   INT            NOT NULL,
    [country_code]     CHAR(2)        NULL,   -- nacionalidad / pais de origen (ISO 3166-1 alfa-2)
    [origin_city]      NVARCHAR(100)  NULL,
    [age_band_code]    VARCHAR(10)    NULL,
    [adults]           TINYINT        NULL,
    [children]         TINYINT        NULL,
    [created_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_guest_profile_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc]   DATETIME2(3)   NOT NULL CONSTRAINT [df_guest_profile_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_guest_profile] PRIMARY KEY CLUSTERED ([guest_profile_id]),
    CONSTRAINT [uq_guest_profile_reservation] UNIQUE ([tenant_id], [reservation_id]),
    CONSTRAINT [fk_guest_profile_reservation] FOREIGN KEY ([tenant_id], [reservation_id]) REFERENCES [analytics].[reservation] ([tenant_id], [reservation_id]),
    CONSTRAINT [fk_guest_profile_age_band] FOREIGN KEY ([age_band_code]) REFERENCES [analytics].[age_band] ([age_band_code])
);
GO
