/*
  Correspondencia entre la referencia de unidad o anuncio que informa una fuente
  (p. ej. el titulo del anuncio en Airbnb) y la unidad configurada del tenant.
  La validacion de cargas la usa antes de intentar coincidencia por nombre de unidad.
  La comparacion es sin mayusculas por la intercalacion de la base (CI).
*/
CREATE TABLE [ops].[unit_source_ref]
(
    [unit_source_ref_id] INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]          INT            NOT NULL,
    [property_id]        INT            NOT NULL,
    [unit_id]            INT            NOT NULL,
    [source_system_code] VARCHAR(30)    NOT NULL,
    [source_unit_ref]    NVARCHAR(200)  NOT NULL,
    [created_at_utc]     DATETIME2(3)   NOT NULL CONSTRAINT [df_unit_source_ref_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_unit_source_ref] PRIMARY KEY CLUSTERED ([unit_source_ref_id]),
    CONSTRAINT [uq_unit_source_ref_tenant_ref] UNIQUE ([tenant_id], [unit_source_ref_id]),
    CONSTRAINT [uq_unit_source_ref_source] UNIQUE ([tenant_id], [source_system_code], [source_unit_ref]),
    CONSTRAINT [fk_unit_source_ref_unit] FOREIGN KEY ([tenant_id], [property_id], [unit_id]) REFERENCES [ops].[unit] ([tenant_id], [property_id], [unit_id]),
    CONSTRAINT [fk_unit_source_ref_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code])
);
GO
