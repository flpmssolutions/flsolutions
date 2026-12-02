-- Version inmutable de un mapeo (ver trigger tr_mapping_version_immutable).
-- La columna de ID de origen es obligatoria: sin ella no hay mapeo valido (v3).
CREATE TABLE [ops].[mapping_version]
(
    [mapping_version_id]          INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                   INT            NOT NULL,
    [import_mapping_id]           INT            NOT NULL,
    [version_number]              INT            NOT NULL,
    [source_id_column]            NVARCHAR(200)  NOT NULL,
    [column_map]                  NVARCHAR(MAX)  NOT NULL,  -- JSON: columna del archivo -> campo canonico, formatos
    [approved_by_user_account_id] INT            NULL,
    [approved_at_utc]             DATETIME2(3)   NULL,
    [created_at_utc]              DATETIME2(3)   NOT NULL CONSTRAINT [df_mapping_version_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_mapping_version] PRIMARY KEY CLUSTERED ([mapping_version_id]),
    CONSTRAINT [uq_mapping_version_tenant_version] UNIQUE ([tenant_id], [mapping_version_id]),
    CONSTRAINT [uq_mapping_version_mapping_number] UNIQUE ([tenant_id], [import_mapping_id], [version_number]),
    CONSTRAINT [fk_mapping_version_import_mapping] FOREIGN KEY ([tenant_id], [import_mapping_id]) REFERENCES [ops].[import_mapping] ([tenant_id], [import_mapping_id]),
    CONSTRAINT [fk_mapping_version_approved_by] FOREIGN KEY ([tenant_id], [approved_by_user_account_id]) REFERENCES [ops].[tenant_membership] ([tenant_id], [user_account_id]),
    CONSTRAINT [ck_mapping_version_source_id_column] CHECK (LEN(LTRIM(RTRIM([source_id_column]))) > 0),
    CONSTRAINT [ck_mapping_version_column_map_json] CHECK (ISJSON([column_map]) = 1),
    CONSTRAINT [ck_mapping_version_number] CHECK ([version_number] >= 1)
);
GO
