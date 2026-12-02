/*
  RLS del esquema analytics (design D4).
  Tablas globales sin RLS: catalogos y fx_rate_daily.
*/
CREATE SECURITY POLICY [security].[policy_analytics]
    -- reservation
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation] BEFORE DELETE,
    -- reservation_status_history
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_status_history],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_status_history] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_status_history] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_status_history] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_status_history] BEFORE DELETE,
    -- reservation_night
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_night],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_night] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_night] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_night] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[reservation_night] BEFORE DELETE,
    -- unit_availability_daily
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[unit_availability_daily],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[unit_availability_daily] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[unit_availability_daily] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[unit_availability_daily] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[unit_availability_daily] BEFORE DELETE,
    -- guest_profile
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[guest_profile],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[guest_profile] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[guest_profile] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[guest_profile] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[guest_profile] BEFORE DELETE,
    -- kpi_daily
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_daily],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_daily] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_daily] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_daily] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_daily] BEFORE DELETE,
    -- kpi_monthly
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_monthly],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_monthly] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_monthly] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_monthly] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_monthly] BEFORE DELETE,
    -- kpi_channel_daily
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_daily],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_daily] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_daily] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_daily] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_daily] BEFORE DELETE,
    -- kpi_channel_monthly
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_monthly],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_monthly] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_monthly] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_monthly] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [analytics].[kpi_channel_monthly] BEFORE DELETE
WITH (STATE = ON, SCHEMABINDING = ON);
GO
