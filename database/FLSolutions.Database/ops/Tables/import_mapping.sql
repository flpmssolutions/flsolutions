CREATE TABLE [ops].[import_mapping]
(
    [import_mapping_id]  INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]          INT           NOT NULL,
    [source_system_code] VARCHAR(30)   NOT NULL,
    [name]               NVARCHAR(100) NOT NULL,
    [is_active]          BIT           NOT NULL CONSTRAINT [df_import_mapping_is_active] DEFAULT (1),
    [created_at_utc]     DATETIME2(3)  NOT NULL CONSTRAINT [df_import_mapping_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_import_mapping] PRIMARY KEY CLUSTERED ([import_mapping_id]),
    CONSTRAINT [uq_import_mapping_tenant_mapping] UNIQUE ([tenant_id], [import_mapping_id]),
    CONSTRAINT [uq_import_mapping_tenant_source_name] UNIQUE ([tenant_id], [source_system_code], [name]),
    CONSTRAINT [fk_import_mapping_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_import_mapping_source_system] FOREIGN KEY ([source_system_code]) REFERENCES [ops].[source_system] ([source_system_code])
);
GO
