/*
  Pedido de recalculo de disponibilidad y KPIs (portal-config, D3).
  El portal no puede ejecutar los procedimientos de calculo (DENY EXECUTE): cuando un cambio de
  configuracion altera los numeros (activar o desactivar una unidad o una propiedad, cambiar la politica
  de ocupacion) deja un pedido aca y el proceso en segundo plano (app_job) lo atiende.
  property_id NULL = todo el tenant.
*/
CREATE TABLE [ops].[recalc_request]
(
    [recalc_request_id]            INT IDENTITY (1, 1) NOT NULL,
    [tenant_id]                    INT           NOT NULL,
    [property_id]                  INT           NULL,
    [reason]                       VARCHAR(40)   NOT NULL,
    [requested_by_user_account_id] INT           NULL,
    [status_code]                  VARCHAR(20)   NOT NULL CONSTRAINT [df_recalc_request_status_code] DEFAULT ('pending'),
    [requested_at_utc]             DATETIME2(3)  NOT NULL CONSTRAINT [df_recalc_request_requested_at_utc] DEFAULT (SYSUTCDATETIME()),
    [processed_at_utc]             DATETIME2(3)  NULL,
    [error_message]                NVARCHAR(400) NULL,
    CONSTRAINT [pk_recalc_request] PRIMARY KEY CLUSTERED ([recalc_request_id]),
    CONSTRAINT [fk_recalc_request_tenant] FOREIGN KEY ([tenant_id]) REFERENCES [ops].[tenant] ([tenant_id]),
    CONSTRAINT [fk_recalc_request_property] FOREIGN KEY ([tenant_id], [property_id]) REFERENCES [ops].[property] ([tenant_id], [property_id]),
    CONSTRAINT [ck_recalc_request_status_code] CHECK ([status_code] = 'pending' OR [status_code] = 'done' OR [status_code] = 'failed')
);
GO
CREATE NONCLUSTERED INDEX [ix_recalc_request_tenant_status] ON [ops].[recalc_request] ([tenant_id], [status_code], [requested_at_utc]);
GO
