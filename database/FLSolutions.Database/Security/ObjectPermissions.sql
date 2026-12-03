/*
  Permisos a nivel objeto que acotan los permisos por esquema de Permissions.sql.
  Los DENY ganan sobre los GRANT de esquema.
*/

/* Catalogos, planes, configuracion de plataforma y plantillas: solo lectura para portal y job. */
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[upload_status]       TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[upload_error_code]   TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[source_system]       TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[membership_role]     TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[subscription_status] TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[subscription_plan]                TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[platform_setting]    TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[ops].[prompt_template]     TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[analytics].[reservation_status]  TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[analytics].[availability_status] TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[analytics].[fx_rate_type]        TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[analytics].[age_band]            TO [app_portal], [app_job];
GO
DENY INSERT, UPDATE, DELETE ON OBJECT::[analytics].[country]             TO [app_portal], [app_job];
GO

/* Altas de tenants y cambios de suscripcion: solo platform_admin. */
DENY INSERT ON OBJECT::[ops].[tenant] TO [app_portal];
GO
DENY INSERT, UPDATE ON OBJECT::[ops].[subscription] TO [app_portal];
GO

/* Auditoria e historiales: solo se agregan filas, nunca se modifican. */
DENY UPDATE, DELETE ON OBJECT::[ops].[audit_event]           TO [app_portal], [app_job];
GO
DENY UPDATE, DELETE ON OBJECT::[ops].[upload_status_history] TO [app_portal], [app_job];
GO
DENY UPDATE, DELETE ON OBJECT::[analytics].[reservation_status_history] TO [app_portal], [app_job];
GO

/* Job: actualiza el estado de las cargas y registra auditoria / resumenes de IA. */
GRANT UPDATE ON OBJECT::[ops].[upload_batch]    TO [app_job];
GO
GRANT INSERT ON OBJECT::[ops].[upload_row_error] TO [app_job];
GO
GRANT INSERT ON OBJECT::[ops].[audit_event]     TO [app_job];
GO
GRANT INSERT, UPDATE ON OBJECT::[ops].[ai_summary] TO [app_job];
GO

/* Job: marca como atendidos los pedidos de recalculo que deja el portal. */
GRANT UPDATE ON OBJECT::[ops].[recalc_request] TO [app_job];
GO

/* Job: revalidar una carga borra sus errores anteriores; usa listas de IDs. */
GRANT DELETE ON OBJECT::[ops].[upload_row_error] TO [app_job];
GO
GRANT EXECUTE ON TYPE::[analytics].[id_list] TO [app_job];
GO

/*
  Proceso de cargas y KPIs: solo el job (design D10). Sin estos DENY, el GRANT EXECUTE del
  portal sobre el esquema analytics, mas el encadenamiento de propiedad, le permitiria
  escribir en analytics a traves de los procedimientos.
*/
DENY EXECUTE ON OBJECT::[analytics].[usp_upload_validate]            TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_upload_import]              TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_kpi_refresh]                TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_reservation_rebuild_nights] TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_unit_availability_rebuild]  TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_recalc_request_process]     TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_reservation_refresh_effective_status] TO [app_portal], [powerbi_reader];
GO
DENY EXECUTE ON OBJECT::[analytics].[usp_tenant_daily_refresh]       TO [app_portal], [powerbi_reader];
GO

/* Lista de tenants con trabajo pendiente: solo para el proceso en segundo plano. */
DENY EXECUTE ON OBJECT::[ops].[usp_list_pending_work] TO [app_portal], [powerbi_reader];
GO

/*
  Inicio del portal: lee los KPIs diarios ya convertidos a la Moneda 1 desde la misma vista que usa
  Power BI, para que los numeros coincidan. El RLS de las tablas de base sigue aplicando al portal.
*/
GRANT SELECT ON OBJECT::[bi].[kpi_daily] TO [app_portal];
GO

/* platform_admin: tenants, planes y suscripciones de todos los clientes. */
GRANT INSERT, UPDATE ON OBJECT::[ops].[tenant]       TO [platform_admin];
GO
GRANT INSERT, UPDATE ON OBJECT::[ops].[subscription] TO [platform_admin];
GO
GRANT INSERT, UPDATE ON OBJECT::[ops].[subscription_plan]         TO [platform_admin];
GO
GRANT INSERT ON OBJECT::[ops].[audit_event]          TO [platform_admin];
GO

/*
  Administracion interna (portal-admin):
  - alta de clientes con su primer administrador (cuenta nueva o existente, y su membresia), D5;
  - ajustes de la plataforma, D8;
  - auditoria de plataforma: el rol agrega y lee; el portal y el job no la ven ni la tocan.
*/
GRANT INSERT ON OBJECT::[ops].[user_account]      TO [platform_admin];
GO
GRANT INSERT ON OBJECT::[ops].[tenant_membership] TO [platform_admin];
GO
GRANT UPDATE ON OBJECT::[ops].[platform_setting]  TO [platform_admin];
GO
GRANT INSERT ON OBJECT::[ops].[platform_audit_event] TO [platform_admin];
GO
DENY SELECT, INSERT, UPDATE, DELETE ON OBJECT::[ops].[platform_audit_event] TO [app_portal], [app_job], [powerbi_reader];
GO
