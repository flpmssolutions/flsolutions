-- Paises (ISO 3166-1 alfa-2) con nombre en espanol, para mostrar la nacionalidad del huesped.
-- Catalogo global: sin tenant_id y sin RLS. Se carga en Seed.Catalogs.sql.
CREATE TABLE [analytics].[country]
(
    [country_code] CHAR(2)       NOT NULL,
    [name]         NVARCHAR(100) NOT NULL,
    CONSTRAINT [pk_country] PRIMARY KEY CLUSTERED ([country_code])
);
GO
