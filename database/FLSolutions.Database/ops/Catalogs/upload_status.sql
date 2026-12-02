-- 12 estados internos de una carga (v2 sec. 6) y su grupo visible en la UI.
CREATE TABLE [ops].[upload_status]
(
    [status_code] VARCHAR(30)   NOT NULL,
    [name]        NVARCHAR(60)  NOT NULL,
    [ui_group]    VARCHAR(30)   NOT NULL,
    [sort_order]  TINYINT       NOT NULL,
    [is_terminal] BIT           NOT NULL,
    CONSTRAINT [pk_upload_status] PRIMARY KEY CLUSTERED ([status_code]),
    CONSTRAINT [ck_upload_status_ui_group] CHECK ([ui_group] = 'processing' OR [ui_group] = 'needs_review' OR [ui_group] = 'completed' OR [ui_group] = 'with_errors' OR [ui_group] = 'cancelled')
);
GO
