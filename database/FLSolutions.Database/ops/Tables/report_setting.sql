-- Preferencias de resumenes por usuario y tenant.
CREATE TABLE [ops].[report_setting]
(
    [report_setting_id] INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]         INT           NOT NULL,
    [user_account_id]   INT           NOT NULL,
    [summary_frequency] VARCHAR(20)   NOT NULL CONSTRAINT [df_report_setting_frequency] DEFAULT ('weekly'),
    [report_currency]   CHAR(3)       NULL,
    [fx_rate_type_code] VARCHAR(20)   NULL,
    [is_email_enabled]  BIT           NOT NULL CONSTRAINT [df_report_setting_is_email_enabled] DEFAULT (1),
    [updated_at_utc]    DATETIME2(3)  NOT NULL CONSTRAINT [df_report_setting_updated_at_utc] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [pk_report_setting] PRIMARY KEY CLUSTERED ([report_setting_id]),
    CONSTRAINT [uq_report_setting_tenant_user] UNIQUE ([tenant_id], [user_account_id]),
    CONSTRAINT [fk_report_setting_membership] FOREIGN KEY ([tenant_id], [user_account_id]) REFERENCES [ops].[tenant_membership] ([tenant_id], [user_account_id]),
    CONSTRAINT [fk_report_setting_fx_rate_type] FOREIGN KEY ([fx_rate_type_code]) REFERENCES [analytics].[fx_rate_type] ([rate_type_code]),
    CONSTRAINT [ck_report_setting_frequency] CHECK ([summary_frequency] = 'none' OR [summary_frequency] = 'weekly' OR [summary_frequency] = 'monthly')
);
GO
