CREATE TABLE [ops].[subscription_status]
(
    [status_code]  VARCHAR(30)  NOT NULL,
    [name]         NVARCHAR(60) NOT NULL,
    [is_read_only] BIT          NOT NULL,  -- 1 = portal en solo lectura y cargas bloqueadas
    CONSTRAINT [pk_subscription_status] PRIMARY KEY CLUSTERED ([status_code])
);
GO
