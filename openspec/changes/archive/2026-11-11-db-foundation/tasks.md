# Tasks

## 1. Andamiaje del proyecto

- [x] 1.1 Instalar `sqlpackage` como herramienta global de dotnet (`dotnet tool install -g microsoft.sqlpackage`) y verificar que `sqlpackage /version` responde
- [x] 1.2 Crear `database/FLSolutions.Database/FLSolutions.Database.sqlproj` (SDK `Microsoft.Build.Sql`, DSP Azure SQL Database, variable SQLCMD `DeployEnvironment` sin valor por defecto) con la estructura de carpetas de design D1, y verificar que `dotnet build database/FLSolutions.Database` genera el `.dacpac` sin errores
- [x] 1.3 Agregar `.gitignore` para `bin/`, `obj/` y `*.dacpac`, y verificar que `git status` (después de `git init`, si el usuario lo aprueba) no lista artefactos de build

## 2. Esquemas, roles y RLS

- [x] 2.1 Crear los esquemas `ops`, `analytics`, `staging`, `security` y `bi`, y los roles `app_portal`, `app_job`, `powerbi_reader` y `platform_admin` con los permisos de design D5 (incluido el `DENY` del lector de Power BI), y verificar que el build pasa
- [x] 2.2 Crear `security.fn_tenant_predicate`, `security.fn_membership_predicate` y `security.fn_user_predicate` (inline, `SCHEMABINDING`) según design D4, y verificar que el build pasa
- [x] 2.3 Crear `ops.usp_list_active_tenants` (`EXECUTE AS OWNER`, devuelve solo `tenant_id`) y verificar que el build pasa

## 3. Catálogos y modelo operativo (`ops`)

- [x] 3.1 Crear las tablas de catálogo: `upload_status` (12 códigos + `ui_group`), `reservation_status` (5), `availability_status` (5), `fx_rate_type`, `source_system` (fuentes de datos), `age_band`, `membership_role`, `subscription_status`, `upload_error_code`; y crear `Scripts/Seed.Catalogs.sql` con MERGE idempotente. Verificar que dos publicaciones seguidas dejan los catálogos idénticos
- [x] 3.2 Crear `ops.tenant`, `ops.plan`, `ops.subscription` y `ops.platform_setting` (con `guest_min_group_size` = 5 en el seed) con PK, `UNIQUE (tenant_id, id)` y FKs compuestas según design D3, y verificar que el build pasa
- [x] 3.3 Crear `ops.user_account` (object id de Entra, email, estado; sin credenciales) y `ops.tenant_membership`, y verificar que el build pasa
- [x] 3.4 Crear `ops.property` (zona horaria de Windows, moneda, `exclude_owner_block_from_availability` con default), `ops.unit_type` y `ops.unit` (con `UNIQUE (tenant_id, property_id, unit_id)`), y verificar que el build pasa
- [x] 3.5 Crear `ops.import_mapping`, `ops.mapping_version` (inmutable, columna de ID de origen NOT NULL), `ops.upload_batch`, `ops.upload_status_history` y `ops.upload_row_error`, y verificar que el build pasa
- [x] 3.6 Crear `ops.audit_event`, `ops.report_setting`, `ops.prompt_template` y `ops.ai_summary`, y verificar que el build pasa

## 4. Modelo analítico y staging

- [x] 4.1 Crear `staging.reservation` (columnas canónicas, `upload_id`, `source_row_number`, `row_hash`, `validation_status`; sin columnas de PII) y verificar que el build pasa
- [x] 4.2 Crear `analytics.reservation` (`UNIQUE (tenant_id, source_system, source_reservation_id)`, `row_hash`, procedencia, estado de fuente y efectivo con origen, `CHECK check_out > check_in`, FK compuesta a unidad y propiedad) y `analytics.reservation_status_history`, y verificar que el build pasa
- [x] 4.3 Crear `analytics.reservation_night` (`UNIQUE (reservation_id, stay_date)`, montos separados, moneda, tasa usada, `is_estimated`, método de reparto) y `analytics.unit_availability_daily` (`UNIQUE (tenant_id, unit_id, date)`), con índices `(tenant_id, fecha)`, y verificar que el build pasa
- [x] 4.4 Crear `analytics.guest_profile` (1:1 con la reserva, atributos opcionales, FK a `age_band`) y `analytics.fx_rate_daily` (global, única por origen, destino, tipo y vigencia), y verificar que el build pasa
- [x] 4.5 Crear `analytics.kpi_daily`, `analytics.kpi_monthly`, `analytics.kpi_channel_daily` y `analytics.kpi_channel_monthly` (las de canal sin columnas de disponibilidad), con unicidad por tenant, propiedad, [canal] y período, índices `(tenant_id, fecha)` y versión de cálculo, y verificar que el build pasa

## 5. Security policies y vistas `bi`

- [x] 5.1 Crear `security.policy_ops`, `security.policy_analytics` y `security.policy_staging` con FILTER y BLOCK sobre todas las tablas con `tenant_id`, más los predicados especiales de `tenant_membership` y `user_account`, y verificar que el build pasa y que `sys.security_predicates` lista todas las tablas de cliente tras publicar
- [x] 5.2 Crear las vistas `bi.user_tenant`, `bi.property`, `bi.unit`, `bi.kpi_daily`, `bi.kpi_monthly`, `bi.kpi_channel_daily`, `bi.kpi_channel_monthly`, `bi.fx_rate_daily` y `bi.guest_mix_monthly` (con umbral desde `ops.platform_setting`), y verificar que el build pasa

## 6. Derivación automática de estados de reserva

- [x] 6.1 Crear `analytics.usp_reservation_refresh_effective_status` (`@as_of_utc` opcional, "hoy" por zona horaria de la propiedad, UPDATE … OUTPUT al historial con origen `system`, idempotente) según design D7, y verificar que el build pasa

## 7. Primer deploy en dev y datos sintéticos

- [x] 7.1 Crear `Scripts/Script.PostDeployment.sql` y `Scripts/Seed.DevData.sql` (dos tenants distinguibles, prefijos `A-`/`B-`, reservas en los 5 estados, un usuario por tenant y uno con membresía en ambos; inserta fijando `SESSION_CONTEXT` por tenant), y verificar que el seed de dev solo corre con `DeployEnvironment=dev`
- [x] 7.2 Publicar en `.\SQLEXPRESS` (base `FLSolutions`) con `DeployEnvironment=dev`, publicar una segunda vez y verificar que el segundo publish no reporta cambios ni duplica datos
- [x] 7.3 Publicar en una base desechable con `DeployEnvironment=prod` y verificar que no hay tenants sintéticos; publicar sin la variable y verificar que falla

## 8. Tests tSQLt

- [x] 8.1 Crear `database/FLSolutions.Database.Tests/` con el instalador de tSQLt (incluido `PrepareServer.sql`), publicarlo sobre la base de dev y verificar que `EXEC tSQLt.RunAll` corre con 0 tests
- [x] 8.2 Escribir la clase `test_tenant_isolation`: lectura filtrada, sesión sin tenant ve 0 filas, consulta por ID de otro tenant, inserción/actualización/borrado cruzado bloqueado, `read_only` del contexto, FK compuesta cruzada, membresías por usuario, cuentas visibles desde un tenant, job con un tenant, permisos por rol con `EXECUTE AS USER` (sin ALTER en el portal, sin SELECT sobre tablas en Power BI, sin escritura de `fx_rate_daily` en el portal). Verificar que `EXEC tSQLt.Run 'test_tenant_isolation'` pasa
- [x] 8.3 Escribir la clase `test_reservation_status`: paso a `in_house`, paso a `completed` desde `in_house` y desde `confirmed`, terminales intactos, zona horaria de la propiedad respetada (reserva justo en el cambio de día UTC vs. Argentina), idempotencia (segunda corrida sin cambios ni historial), historial con origen `system` y sin carga. Verificar que la clase pasa
- [x] 8.4 Escribir la clase `test_import_tracking`: 12 estados con su grupo de UI, estado inexistente rechazado, versión de mapeo inmutable con ID de origen obligatorio, error por fila asociado a la carga. Verificar que la clase pasa
- [x] 8.5 Escribir la clase `test_schema_rules`: `tenant_id` NOT NULL en toda tabla no global, índices `(tenant_id, fecha)` en noches, disponibilidad y KPIs, KPIs por canal sin columnas de disponibilidad, ninguna columna con nombres de PII (name, document, phone, email, address) fuera de `ops.user_account`, `bi.guest_mix_monthly` omite grupos bajo el umbral, zonas horarias del seed válidas en `sys.time_zone_info`. Verificar que la clase pasa

## 9. Documentación e integración

- [x] 9.1 Completar la sección **Comandos** de `CLAUDE.md` (instalar sqlpackage, build, publish local con `DeployEnvironment`, publicar tests, `tSQLt.RunAll`, test individual) y agregar el esquema `bi`, y verificar que cada comando documentado corre tal cual está escrito
- [x] 9.2 Corrida integral desde cero: borrar la base de dev, build, publish dev, publish tests, `EXEC tSQLt.RunAll`. Verificar que todos los tests pasan

## Workflow follow-up

- Revisar el change y archivarlo con `/opsx:archive` cuando esté implementado.
- El change siguiente (procedimientos de ingesta staging → analytics y KPIs) aplicará la regla "la fuente prevalece" y llamará a `usp_reservation_refresh_effective_status` después de cada carga.
