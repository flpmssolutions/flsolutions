CREATE TABLE [ops].[unit]
(
    [unit_id]        INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]      INT           NOT NULL,
    [property_id]    INT           NOT NULL,
    [unit_type_id]   INT           NULL,
    [name]           NVARCHAR(100) NOT NULL,
    [capacity]       TINYINT       NULL,
    [status_code]    VARCHAR(20)   NOT NULL CONSTRAINT [df_unit_status_code] DEFAULT ('active'),
    [created_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_unit_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_unit_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_unit] PRIMARY KEY CLUSTERED ([unit_id]),
    CONSTRAINT [uq_unit_tenant_unit] UNIQUE ([tenant_id], [unit_id]),
    -- Permite que reservas y noches garanticen unidad <-> propiedad con una sola FK.
    CONSTRAINT [uq_unit_tenant_property_unit] UNIQUE ([tenant_id], [property_id], [unit_id]),
    CONSTRAINT [uq_unit_tenant_property_name] UNIQUE ([tenant_id], [property_id], [name]),
    CONSTRAINT [fk_unit_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [fk_unit_unit_type] FOREIGN KEY ([tenant_id], [property_id], [unit_type_id]) REFERENCES [ops].[unit_type] ([tenant_id], [property_id], [unit_type_id]),
    CONSTRAINT [ck_unit_status_code] CHECK ([status_code] = 'active' OR [status_code] = 'inactive')
);
GO
