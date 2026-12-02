CREATE TABLE [ops].[membership_role]
(
    [role_code] VARCHAR(30)   NOT NULL,
    [name]      NVARCHAR(60)  NOT NULL,
    CONSTRAINT [pk_membership_role] PRIMARY KEY CLUSTERED ([role_code])
);
GO
