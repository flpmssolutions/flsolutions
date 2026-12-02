-- Planes comerciales (global).
CREATE TABLE [ops].[subscription_plan]
(
    [plan_id]        INT IDENTITY (1, 1) NOT NULL,
    [plan_code]      VARCHAR(30)   NOT NULL,
    [name]           NVARCHAR(100) NOT NULL,
    [max_units]      INT           NULL,
    [max_users]      INT           NULL,
    [is_active]      BIT           NOT NULL CONSTRAINT [df_subscription_plan_is_active] DEFAULT (1),
    [created_at_utc] DATETIME2(3)  NOT NULL CONSTRAINT [df_subscription_plan_created_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_subscription_plan] PRIMARY KEY CLUSTERED ([plan_id]),
    CONSTRAINT [uq_subscription_plan_plan_code] UNIQUE ([plan_code])
);
GO
