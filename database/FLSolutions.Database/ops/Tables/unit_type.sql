CREATE TABLE [ops].[unit_type]
(
    [unit_type_id]   INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]      INT           NOT NULL,
    [property_id]    INT           NOT NULL,
    [name]           NVARCHAR(100) NOT NULL,
    [capacity]       TINYINT       NULL,
    [created_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_unit_type_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_unit_type] PRIMARY KEY CLUSTERED ([unit_type_id]),
    CONSTRAINT [uq_unit_type_tenant_unit_type] UNIQUE ([tenant_id], [unit_type_id]),
    CONSTRAINT [uq_unit_type_tenant_property_unit_type] UNIQUE ([tenant_id], [property_id], [unit_type_id]),
    CONSTRAINT [uq_unit_type_tenant_property_name] UNIQUE ([tenant_id], [property_id], [name]),
    CONSTRAINT [fk_unit_type_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id])
);
GO
