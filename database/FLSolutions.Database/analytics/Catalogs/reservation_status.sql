CREATE TABLE [analytics].[reservation_status]
(
    [status_code] VARCHAR(30)  NOT NULL,
    [name]        NVARCHAR(60) NOT NULL,
    [sort_order]  TINYINT      NOT NULL,
    [is_terminal] BIT          NOT NULL,
    CONSTRAINT [pk_reservation_status] PRIMARY KEY CLUSTERED ([status_code])
);
GO
