/*
  RLS del esquema ops (design D4).
  FILTER: que filas se ven. BLOCK: impide insertar/mover filas a otro tenant y
  modificar/borrar filas de otro tenant.
  Tablas globales sin RLS: catalogos, subscription_plan, platform_setting, prompt_template.
*/
CREATE SECURITY POLICY [security].[policy_ops]
    -- tenant
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant] BEFORE DELETE,
    -- subscription
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[subscription],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[subscription] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[subscription] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[subscription] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[subscription] BEFORE DELETE,
    -- user_account (sin tenant_id): visible para el propio usuario o desde un tenant donde es miembro.
    -- Sin BLOCK AFTER INSERT: el alta ocurre en el primer login, antes de existir membresia.
    ADD FILTER PREDICATE [security].[fn_user_predicate]([user_account_id]) ON [ops].[user_account],
    ADD BLOCK PREDICATE [security].[fn_user_predicate]([user_account_id]) ON [ops].[user_account] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_user_predicate]([user_account_id]) ON [ops].[user_account] BEFORE DELETE,
    -- tenant_membership: se ve por tenant o por usuario de la sesion; se escribe solo dentro del tenant.
    ADD FILTER PREDICATE [security].[fn_membership_predicate]([tenant_id], [user_account_id]) ON [ops].[tenant_membership],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant_membership] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant_membership] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant_membership] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[tenant_membership] BEFORE DELETE,
    -- property
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[property],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[property] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[property] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[property] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[property] BEFORE DELETE,
    -- unit_type
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_type],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_type] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_type] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_type] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_type] BEFORE DELETE,
    -- unit
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit] BEFORE DELETE,
    -- unit_source_ref
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_source_ref],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_source_ref] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_source_ref] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_source_ref] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[unit_source_ref] BEFORE DELETE,
    -- import_mapping
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[import_mapping],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[import_mapping] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[import_mapping] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[import_mapping] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[import_mapping] BEFORE DELETE,
    -- mapping_version
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[mapping_version],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[mapping_version] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[mapping_version] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[mapping_version] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[mapping_version] BEFORE DELETE,
    -- upload_batch
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_batch],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_batch] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_batch] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_batch] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_batch] BEFORE DELETE,
    -- upload_status_history
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_status_history],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_status_history] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_status_history] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_status_history] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_status_history] BEFORE DELETE,
    -- upload_row_error
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_row_error],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_row_error] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_row_error] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_row_error] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[upload_row_error] BEFORE DELETE,
    -- audit_event
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[audit_event],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[audit_event] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[audit_event] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[audit_event] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[audit_event] BEFORE DELETE,
    -- report_setting
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[report_setting],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[report_setting] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[report_setting] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[report_setting] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[report_setting] BEFORE DELETE,
    -- recalc_request
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[recalc_request],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[recalc_request] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[recalc_request] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[recalc_request] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[recalc_request] BEFORE DELETE,
    -- ai_summary
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[ai_summary],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[ai_summary] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[ai_summary] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[ai_summary] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [ops].[ai_summary] BEFORE DELETE
WITH (STATE = ON, SCHEMABINDING = ON);
GO
