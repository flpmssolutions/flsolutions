# Design

## Context

El repo no tiene código. Las decisiones de modelo ya están fijadas en `CLAUDE.md` (sección *Modelo de datos — decisiones vigentes*); la motivación está en `proposal.md` y los requisitos en `specs/`. Este documento explica cómo construirlo.

Entorno observado en la PC de desarrollo:
- .NET SDK 9.0.304 instalado.
- `sqlcmd` instalado; `sqlpackage` **no** instalado.
- Instancia local **SQL Server Express** (`.\SQLEXPRESS`) en ejecución. `CLAUDE.md` indica SQL Server Developer para dev; Express sirve para este change (RLS, `SESSION_CONTEXT` y tSQLt funcionan igual), con límite de 10 GB por base y sin SQL Agent, ninguno relevante con datos sintéticos.

Producción será Azure SQL Database: el proyecto debe compilar con target Azure SQL y no usar nada que Azure SQL no soporte (CLR, cross-database, SQL Agent).

## Goals / Non-Goals

**Goals:**
- Un único proyecto `.sqlproj` que despliegue de forma idempotente (DacFx) el esquema completo en dev y en Azure.
- Aislamiento entre tenants impuesto por la base, verificable con tSQLt.
- Catálogos y datos sintéticos cargados por scripts post-deploy repetibles.

**Non-Goals:**
- Procedimientos de ingesta staging → analytics y cálculo de KPIs (change siguiente). Solo se crea el procedimiento de derivación de estados.
- Creación de logins/usuarios con credenciales: el proyecto define roles; los usuarios concretos se crean por ambiente.
- Pipeline de GitHub Actions (se documentan los comandos que usará).

## Decisions

### D1. Estructura del proyecto

```
database/
  FLSolutions.Database/
    FLSolutions.Database.sqlproj        (SDK Microsoft.Build.Sql, DSP = Azure SQL Database)
    Security/       schemas, roles, fn_tenant_predicate, security policies
    ops/Tables/  ops/Views/
    analytics/Tables/  analytics/Views/  analytics/StoredProcedures/
    staging/Tables/
    Scripts/
      Script.PostDeployment.sql         (orquesta con :r)
      Seed.Catalogs.sql                 (MERGE idempotente de catálogos)
      Seed.DevData.sql                  (solo si $(DeployEnvironment) = 'dev')
  FLSolutions.Database.Tests/
    tSQLt/ (instalador de tSQLt)  Tests/ (clases de test)  Run-Tests.ps1
```

- **SDK-style (`Microsoft.Build.Sql`)** en lugar del `.sqlproj` clásico: compila con `dotnet build` sin Visual Studio, que es lo que usará GitHub Actions.
- **Target Azure SQL Database**: el build falla si se usa algo no soportado en prod.
- **Tests en proyecto aparte**: tSQLt requiere CLR, que Azure SQL no soporta. El proyecto de tests se despliega solo en la instancia local y en el contenedor de SQL Server de CI, nunca en Azure.

### D2. Convenciones de tipos y nombres

| Concepto | Tipo / regla |
|---|---|
| PK internas | `INT IDENTITY` (`BIGINT` en `reservation_night`, `unit_availability_daily`, `staging.reservation`, `audit_event`) |
| `tenant_id` | `INT` |
| Montos | `DECIMAL(19,4)` |
| Tasas de cambio | `DECIMAL(19,8)` |
| Monedas | `CHAR(3)` ISO 4217 |
| Fechas de estadía | `DATE` |
| Timestamps | `DATETIME2(3)` en UTC, columnas `*_at_utc` |
| Catálogos | Tablas con PK `VARCHAR(30)` = código estable (`in_house`, `requires_mapping`…) + nombre visible en español |
| Nombres | `snake_case`, singular; PK `pk_<tabla>`, FK `fk_<tabla>_<ref>`, UQ `uq_…`, CK `ck_…`, IX `ix_…` |
| Zona horaria de propiedad | Id de Windows (`Argentina Standard Time`), porque `AT TIME ZONE` de SQL Server usa esos ids |

Catálogos como **tablas con FK** en vez de `CHECK` con listas: se pueden leer desde el portal y Power BI con nombre visible y grupo de UI, y agregar un valor es un `MERGE` en el seed, no un cambio de esquema.

### D3. Patrón de tenant y FKs compuestas

- Cada tabla de cliente: `PRIMARY KEY CLUSTERED (<id>)` + `UNIQUE (tenant_id, <id>)`.
- Toda FK entre tablas de cliente es compuesta: `FOREIGN KEY (tenant_id, property_id) REFERENCES ops.property (tenant_id, property_id)`.
- `reservation` referencia `(tenant_id, unit_id)`; la coherencia unidad ↔ propiedad se garantiza con la FK compuesta `(tenant_id, property_id, unit_id)` contra un `UNIQUE (tenant_id, property_id, unit_id)` en `ops.unit`.
- Alternativa descartada: clustered por `(tenant_id, id)`. Mejora la localidad por tenant, pero con volúmenes de piloto no se justifica y complica las FKs. Los índices `(tenant_id, fecha)` cubren las consultas analíticas.

### D4. RLS

Función inline con `SCHEMABINDING` en `security`:

```
security.fn_tenant_predicate(@tenant_id INT) RETURNS TABLE
  WHERE @tenant_id = CAST(SESSION_CONTEXT(N'tenant_id') AS INT)
     OR IS_MEMBER('platform_admin') = 1
     OR IS_MEMBER('powerbi_reader') = 1      -- solo efectivo vía vistas (ver D6)
     OR IS_MEMBER('db_owner') = 1            -- agregado en la implementación (ver abajo)
```

- *Ajuste de implementación:* el predicado también deja pasar a `db_owner`. Hace falta para que `ops.usp_list_active_tenants` (`EXECUTE AS OWNER`) vea todos los tenants y para que los scripts de deploy funcionen. No agrega exposición: un `db_owner` puede desactivar las policies igual, y los usuarios de la aplicación nunca son `db_owner`.

- Una security policy por esquema (`security.policy_ops`, `security.policy_analytics`, `security.policy_staging`), con `FILTER` y `BLOCK AFTER INSERT`, `BLOCK AFTER UPDATE` y `BLOCK BEFORE UPDATE`/`BEFORE DELETE` sobre cada tabla con `tenant_id`.
- La API fija el contexto con `sp_set_session_context @key=N'tenant_id', @value=@id, @read_only=1`. Con `read_only` el tenant no puede cambiarse en la misma sesión. Pool de conexiones: el connection pool de SqlClient ejecuta `sp_reset_connection` al reutilizar una conexión, lo que limpia el contexto de sesión.
- **Membresías y usuarios** (D4b): `tenant_membership` usa un segundo predicado `fn_membership_predicate(@tenant_id, @user_id)` que deja pasar la fila si coincide el tenant de la sesión **o** el `user_account_id` de la sesión (`SESSION_CONTEXT(N'user_id')`), para que el servidor resuelva los tenants de un usuario antes de fijar uno. `user_account` (sin `tenant_id`) usa `fn_user_predicate`: la fila es visible si es el usuario de la sesión o si tiene membresía en el tenant de la sesión.
- **Sin bypass para el job**: el job usa el rol `app_job` y fija contexto tenant por tenant. Para listar los tenants activos usa `ops.usp_list_active_tenants`, un procedimiento con `EXECUTE AS OWNER` que devuelve solo `tenant_id` (sin datos de negocio).
- Alternativa descartada: un flag `is_admin` en `SESSION_CONTEXT` para el bypass. Cualquier sesión puede fijar una clave de contexto; la pertenencia a un rol, en cambio, la controla la base.

### D5. Roles

| Rol | Permisos |
|---|---|
| `app_portal` | `SELECT/INSERT/UPDATE` en `ops` y `staging`; `SELECT` en `analytics`; `EXECUTE` en procedimientos; `SELECT` en `fx_rate_daily`. Sin `DELETE` en `audit_event` ni historiales |
| `app_job` | `SELECT/INSERT/UPDATE/DELETE` en `analytics` y `staging`; `SELECT` en `ops`; escritura en `fx_rate_daily`; `EXECUTE` en procedimientos |
| `powerbi_reader` | `SELECT` solo en el esquema `bi` (vistas); `DENY SELECT` explícito en `ops`, `analytics`, `staging` |
| `platform_admin` | `SELECT/UPDATE` en `ops.tenant`, `ops.subscription`, `ops.plan`; `INSERT` en `ops.audit_event` |

Ninguno es `db_owner` ni tiene `ALTER`/`CONTROL`. Los usuarios concretos (identidades administradas en Azure, usuarios SQL locales en dev) se crean con un script por ambiente fuera del dacpac.

### D6. Vistas para Power BI en un esquema `bi`

Se agrega un quinto esquema, `bi`, solo con vistas: `bi.user_tenant`, `bi.kpi_daily`, `bi.kpi_monthly`, `bi.kpi_channel_daily`, `bi.kpi_channel_monthly`, `bi.property`, `bi.unit`, `bi.guest_mix_monthly` (agregado con umbral) y `bi.fx_rate_daily`.

- Así el permiso de `powerbi_reader` es un único `GRANT SELECT ON SCHEMA::bi`, y es imposible que lea una tabla por omisión.
- Las vistas pertenecen a `dbo`; por encadenamiento de propiedad el lector no necesita permisos sobre las tablas, pero el RLS se sigue evaluando con el usuario que llama. Por eso el predicado deja pasar a `powerbi_reader` (lee todos los tenants; el aislamiento lo hace el RLS de Power BI con `bi.user_tenant`).
- `bi.user_tenant` = `user_account.email` ⨝ `tenant_membership` donde ambos están activos.
- Umbral de agregación de huéspedes: valor en `ops.platform_setting` (`guest_min_group_size`, por defecto 5); `bi.guest_mix_monthly` filtra con `HAVING COUNT(*) >= umbral`.

### D7. Estado efectivo de reservas

Columnas en `analytics.reservation`: `source_status_code`, `effective_status_code`, `effective_status_origin` (`file` | `system`), `effective_status_changed_at_utc`.

`analytics.usp_reservation_refresh_effective_status` (sin parámetro de tenant: opera sobre lo que el RLS deja ver, es decir, el tenant de la sesión):

1. Calcula "hoy" por propiedad: `CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE p.time_zone AS DATE)`.
2. Un único `UPDATE … OUTPUT` que aplica:
   - `confirmed` y `check_in <= hoy < check_out` → `in_house`
   - (`confirmed` | `in_house`) y `check_out <= hoy` → `completed`
3. Inserta las filas de `OUTPUT` en `reservation_status_history` con origen `system`.
4. Es idempotente: las condiciones solo matchean filas que todavía no están en el estado destino.

Los terminales (`completed`, `cancelled`, `no_show`) nunca están en el `WHERE`. La regla "la fuente prevalece" la aplica el procedimiento de ingesta (change siguiente): fija `effective = source` con origen `file` y luego llama a este procedimiento. Este change deja el procedimiento listo y probado de forma aislada.

Para testear con una fecha fija, el procedimiento acepta un parámetro opcional `@as_of_utc DATETIME2(3) = NULL` (por defecto la hora actual).

### D8. Datos sintéticos y post-deploy

- `Script.PostDeployment.sql` siempre corre `Seed.Catalogs.sql` (MERGE: inserta, actualiza nombres y grupos, nunca borra códigos en uso).
- `Seed.DevData.sql` corre solo si `$(DeployEnvironment) = 'dev'` (variable SQLCMD declarada en el `.sqlproj`, sin valor por defecto, así que un publish sin la variable falla en vez de asumir dev).
- Dos tenants muy distinguibles: **"Tenant A — Cabañas del Lago"** (ARS, Bariloche, 3 cabañas) y **"Tenant B — Lofts Palermo"** (USD, CABA, 2 lofts), con IDs de origen y montos que no se superponen (prefijos `A-`/`B-`), reservas en los 5 estados y un usuario por tenant más uno con membresía en ambos.
- *Ajuste de implementación:* el seed corre como `db_owner`, que pasa el RLS, así que no fija `SESSION_CONTEXT`. Los predicados de bloqueo se ejercitan en los tests (`test_tenant_isolation`), impersonando a los roles de aplicación.

### D9. Tests tSQLt

- Instalación: `PrepareServer.sql` + `tSQLt.class.sql` sobre la base de dev (requiere CLR habilitado en la instancia local).
- Las tablas protegidas por una security policy con `SCHEMABINDING` **no** se pueden reemplazar con `tSQLt.FakeTable`. Los tests de aislamiento y de estados usan las tablas reales dentro de la transacción de tSQLt (que hace rollback). Para probar permisos por rol, `EXECUTE AS USER` con usuarios sin login creados en el setup del test.
- Clases: `test_tenant_isolation`, `test_session_context`, `test_reservation_status`, `test_import_tracking`, `test_schema_rules` (inspección de metadatos: `tenant_id` presente, RLS en toda tabla con `tenant_id`, índices `(tenant_id, fecha)`, ausencia de columnas de PII) y `test_analytics_facts`.
- *Ajustes de implementación:*
  - Los tests no son un `.sqlproj`: son scripts `.sql` desplegados y ejecutados por `Run-Tests.ps1`, que usa `System.Data.SqlClient`. El `sqlcmd` instalado en la PC no tiene el driver ODBC 17, y `SQLPS` queda bloqueado por la política de ejecución.
  - Cada clase corre en su propia conexión: `test_session_context` deja el tenant en solo lectura y eso no se puede deshacer en la misma sesión.
  - La impersonación se hace con SQL dinámico (`test_util.run_as`), que corta el encadenamiento de propiedad. Así se evalúan los permisos reales del rol.
  - Los permisos de DDL se verifican con `HAS_PERMS_BY_NAME`: un DDL rechazado condena la transacción de tSQLt.
  - `tr_mapping_version_immutable` pasó a ser `INSTEAD OF` con `RAISERROR` y `XACT_ABORT OFF`, por la misma razón.

### D10. Comandos

Los comandos vigentes están en `CLAUDE.md` → **Comandos**. Diferencias respecto del plan original:
- `sqlpackage` 170.x pide el runtime .NET 8.0.30 o posterior. Con .NET 9 se usa `DOTNET_ROLL_FORWARD=Major`.
- El publish a SQL Server local lleva `/p:AllowIncompatiblePlatform=true`, porque el dacpac apunta a Azure SQL.
- Tests: `powershell -ExecutionPolicy Bypass -File database/FLSolutions.Database.Tests/Run-Tests.ps1`.

### D11. Ajustes de esquema surgidos en la implementación

- `ops.plan` → `ops.subscription_plan`: `PLAN` es palabra reservada de T-SQL, y una consulta sin corchetes falla.
- Los `CHECK` con `IN (...)` se escriben con `OR`, y `DAY()` con `DATEPART`. SQL Server guarda la forma normalizada y DacFx recreaba esos constraints en cada deploy; con esta forma el `DeployReport` queda vacío.
- `usp_reservation_refresh_effective_status` informa la cantidad de cambios con un parámetro `OUTPUT` (`@reservations_changed`) en lugar de un result set.

## Risks / Trade-offs

- [El bypass de `powerbi_reader` en el predicado hace que el aislamiento de Power BI dependa del RLS de Power BI] → Es el diseño que exigen `CLAUDE.md` y la v3. Se mitiga con `DENY` sobre tablas, vistas solo de agregados y la prueba de dos usuarios en cada publicación del reporte.
- [`IS_MEMBER` en el predicado se evalúa por fila y puede costar rendimiento] → Con volúmenes de piloto es despreciable. Si molesta, se mueve a un `CROSS APPLY` sobre una constante de sesión.
- [Una conexión que no limpia el contexto podría heredar el tenant] → `read_only=1` más el `sp_reset_connection` del pool. Además hay un test que valida que una sesión nueva sin contexto ve 0 filas.
- [Las tablas con RLS no se pueden falsear con FakeTable, así que los tests son más lentos y dependen de datos reales] → Rollback por test y fixtures mínimos por test.
- [Express en dev vs Azure SQL en prod] → El target del proyecto es Azure SQL, así que el build rechaza lo incompatible. Se recomienda migrar dev a Developer cuando haga falta SQL Agent o más de 10 GB.
- [`AT TIME ZONE` con un id de Windows mal escrito falla en tiempo de ejecución] → `CHECK` contra `sys.time_zone_info` no es posible en una restricción. Se valida en el procedimiento que crea o edita propiedades (portal) y con un test que recorre las propiedades del seed.
- [In-House derivado puede ser incorrecto si el huésped no llegó (no-show no informado)] → Aceptado: la fuente prevalece y corrige en la siguiente carga. Queda documentado en la explicación del KPI.

## Migration Plan

Es greenfield, no hay datos que migrar. El primer deploy en dev se hace con `sqlpackage` contra `.\SQLEXPRESS`. El deploy a Azure llegará en el mes 3 con el mismo dacpac y `DeployEnvironment=prod`. Rollback: volver a publicar el dacpac anterior; DacFx bloquea cambios con pérdida de datos por defecto (`BlockOnPossibleDataLoss=true`).

## Open Questions

- Umbral mínimo de agregación de huéspedes: la v2 pide umbrales pero no da un número. Se usa 5 como valor configurable en `ops.platform_setting`. Cambiarlo no altera el esquema.
- Catálogo de rangos etarios: se propone `0-17`, `18-24`, `25-34`, `35-44`, `45-54`, `55-64`, `65+`. Es dato de seed y se puede ajustar sin cambiar el diseño.
