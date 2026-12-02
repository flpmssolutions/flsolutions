-- Rangos etarios: nunca se guarda edad exacta ni fecha de nacimiento.
CREATE TABLE [analytics].[age_band]
(
    [age_band_code] VARCHAR(10)  NOT NULL,
    [name]          NVARCHAR(30) NOT NULL,
    [min_age]       TINYINT      NOT NULL,
    [max_age]       TINYINT      NULL,
    [sort_order]    TINYINT      NOT NULL,
    CONSTRAINT [pk_age_band] PRIMARY KEY CLUSTERED ([age_band_code])
);
GO
