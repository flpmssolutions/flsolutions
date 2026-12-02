CREATE TABLE [analytics].[fx_rate_type]
(
    [rate_type_code] VARCHAR(20)  NOT NULL,
    [name]           NVARCHAR(60) NOT NULL,
    CONSTRAINT [pk_fx_rate_type] PRIMARY KEY CLUSTERED ([rate_type_code])
);
GO
