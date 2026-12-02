CREATE TABLE [ops].[property]
(
    [property_id]    INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]      INT           NOT NULL,
    [name]           NVARCHAR(200) NOT NULL,
    -- Id de zona horaria de Windows (sys.time_zone_info), usado por AT TIME ZONE.
    [time_zone]      VARCHAR(64)   NOT NULL CONSTRAINT [df_property_time_zone] DEFAULT ('Argentina Standard Time'),
    [country_code]   CHAR(2)       NOT NULL CONSTRAINT [df_property_country_code] DEFAULT ('AR'),
    [city]           NVARCHAR(100) NULL,
    [currency]       CHAR(3)       NOT NULL,
    -- Politica de ocupacion: 1 = los bloqueos del propietario no cuentan como noches disponibles
    -- y se reportan aparte. out_of_service siempre se excluye.
    [exclude_owner_block_from_availability] BIT NOT NULL CONSTRAINT [df_property_exclude_owner_block] DEFAULT (1),
    [status_code]    VARCHAR(20)   NOT NULL CONSTRAINT [df_property_status_code] DEFAULT ('active'),
    [created_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_property_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    [updated_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_property_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_property] PRIMARY KEY CLUSTERED ([property_id]),
    CONSTRAINT [uq_property_tenant_property] UNIQUE ([tenant_id], [property_id]),
    CONSTRAINT [uq_property_tenant_name] UNIQUE ([tenant_id], [name]),
    CONSTRAINT [fk_property_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [ck_property_status_code] CHECK ([status_code] = 'active' OR [status_code] = 'inactive')
);
GO
