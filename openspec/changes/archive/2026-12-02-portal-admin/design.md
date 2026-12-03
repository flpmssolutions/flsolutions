# Design

## Context

- Ver `proposal.md` (Why) y `specs/platform-admin`.
- Ya existe: el rol `platform_admin` (`SELECT` en `ops`; `INSERT/UPDATE` en `tenant`, `subscription`, `subscription_plan`; `INSERT` en `audit_event`), que el RLS deja pasar en todos los clientes. También `DbRole.Admin` / `dev_admin` y los triggers `tr_tenant_audit` y `tr_subscription_audit`, que auditan cada alta o cambio con el `user_id` de `SESSION_CONTEXT` y tipo de actor `platform_admin`. El portal ya pone en solo lectura a un cliente suspendido (`ReadOnlySubscriptionFilter`), y `PlatformSettingsService` lee los ajustes sin caché.
- Falta: el rol no puede crear cuentas ni membresías ni cambiar `platform_setting`. `audit_event.tenant_id` es obligatorio, así que un cambio global no tiene dónde auditarse. `OpenAdminAsync` no fija el usuario, así que los triggers registran `actor_user_account_id = NULL`. El middleware obliga a elegir cliente en toda página que no sea `/Cuenta`.

## Goals / Non-Goals

**Goals:**
- Que el equipo de FL haga desde el portal todo lo que hoy hace por SQL para operar pilotos, con la identidad `platform_admin` y su usuario en cada evento de auditoría.

**Non-Goals:**
- Un portal de administración separado o con otro ingreso: es la misma aplicación, con una política más.
- Ver o cambiar datos de reservas, unidades o cargas de un cliente ("ver como el cliente").

## Decisions

### D1. Quién es administrador: lista de emails en la configuración
`Admin:Emails` (lista, comparación sin mayúsculas). La política `PlatformAdmin` exige sesión y que el email de la sesión esté en la lista. Se aplica a la carpeta `/Admin` y, además, cada servicio de `FLSolutions.Core/Admin` recibe un `AdminActor(UserAccountId, Email)` que solo se puede construir desde la política. Lista vacía ⇒ nadie entra. En dev, `appsettings.Development.json` trae `soporte@fl.test`; en prod se carga por configuración (Key Vault).
- *Alternativa descartada:* un rol en `tenant_membership`. Un administrador de FL no pertenece a ningún cliente, y agregar un "cliente FL" mezclaría datos de plataforma con datos de clientes.

### D2. Cuenta sintética de soporte en dev
Script nuevo `Scripts/Seed.DevPlatformAdmin.sql`, idempotente y solo para `DeployEnvironment = dev`. Crea `soporte@fl.test` ("Soporte FL") sin membresías. Va aparte de `Seed.DevData.sql` porque ese corta si los datos ya existen, y así la cuenta llega también a bases ya publicadas.

### D3. Sin cliente elegido en `/Admin`
`TenantContextMiddleware.RequiresTenant` exceptúa `/Admin`. Un usuario sin clientes que es administrador ve en `/Cuenta/Cliente` un enlace a la administración, y el menú suma "Administración" para quien esté en la lista. Las páginas de `/Admin` no usan `RequestContext.Tenant`.

### D4. Conexión de administración con el usuario en la sesión
`OpenAdminAsync(int? userAccountId = null)` fija `user_id` (sin `tenant_id`). Los triggers existentes ya toman ese valor, así que cada cambio de cliente o suscripción queda con el usuario de FL que lo hizo. El ingreso de desarrollo sigue llamándolo sin usuario.

### D5. Alta de clientes en una transacción, sin procedimiento
`TenantAdminService.CreateAsync`, con `DbRole.Admin` y en una transacción, hace cuatro cosas:
1. `INSERT` en `ops.tenant`, que audita por trigger.
2. `INSERT` en `ops.subscription`, que audita por trigger.
3. Busca la cuenta por email. El rol ve todas las cuentas porque el predicado de usuarios deja pasar a `platform_admin`. Si no existe, la crea sin `entra_object_id`.
4. `INSERT` en `ops.tenant_membership` con rol `admin` y un `audit_event` `membership.invited` del cliente nuevo.

Para eso: `GRANT INSERT ON ops.user_account` y `ON ops.tenant_membership` a `platform_admin`.
- *Alternativa descartada:* reutilizar `usp_membership_invite`. Exige un administrador del tenant en la sesión, que en un cliente recién creado no existe.
- *Alternativa descartada:* un procedimiento `EXECUTE AS OWNER`. El rol ya ve todas las cuentas, así que no hay nada que esconder, y en .NET la validación y los mensajes quedan junto al resto.

### D6. Cambios de suscripción y auditoría más completa
`UPDATE` directo con `DbRole.Admin`. Las reglas viven en `SubscriptionAdminService`: en prueba exige fecha de fin; el plan tiene que estar activo, salvo que sea el que ya tenía; las unidades contratadas son vacías o mayores que 0. Al pasar a `suspended` se completa `suspended_at_utc`, y al salir de `suspended` se limpia. Se extiende `tr_subscription_audit` para que el JSON de detalles incluya también unidades contratadas, fin de la prueba y la nota. Es solo el cuerpo del trigger: no cambia ninguna tabla.

### D7. Planes
`PlanAdminService`: alta, edición de nombre, tope de unidades y activo. El código es único y no se cambia después de creado. No se usa `max_users`, que sigue sin aplicarse (no fue acordado). Un plan no es de ningún cliente, así que cada alta o cambio queda en `ops.platform_audit_event` (D8), en la misma transacción.

### D8. Ajustes: catálogo en código y auditoría de plataforma
`PlatformSettingCatalog` define cada clave editable con su tipo y sus límites:
- `powerbi_report_url`: `https` o vacío.
- `alert_days_without_upload`: de 1 a 365.
- `alert_estimated_nights_pct`: de 1 a 100.
- `alert_unit_idle_days`: de 1 a 730.

`guest_min_group_size` es de solo lectura (decisión vigente de no bajarlo). Una clave fuera del catálogo se rechaza. Cada cambio hace, en una transacción, el `UPDATE` de `ops.platform_setting` (con `GRANT UPDATE` a `platform_admin`) y un evento en la tabla nueva `ops.platform_audit_event`, con acción `setting.updated` y detalles `{"from": …, "to": …}`.

`ops.platform_audit_event` es la auditoría de lo que no pertenece a ningún cliente (ajustes y planes). Tiene la misma forma que `audit_event` pero sin `tenant_id`: actor (usuario y login), acción, recurso, detalles JSON y fecha. Es global, sin RLS, igual que `platform_setting`. `platform_admin` tiene `INSERT` y `SELECT`, y nadie tiene `UPDATE` ni `DELETE` (un trigger `INSTEAD OF` lo garantiza también para el dueño). El historial de la pantalla de ajustes sale de esta tabla.
- *Alternativa descartada:* hacer `audit_event.tenant_id` opcional. Cambiar la nulabilidad de una columna de una tabla con RLS arriesga que DacFx reconstruya la tabla, y eso está bloqueado.

### D9. Consulta de auditoría
`SELECT TOP (200)` de `audit_event` por cliente, ordenado del más nuevo al más viejo, con el email del actor si lo hay. El JSON de detalles se muestra como texto. Es solo lectura: el rol ya tiene `SELECT` en `ops`.

### D10. Páginas
- `/Admin` (clientes)
- `/Admin/Cliente/Nuevo`
- `/Admin/Cliente/{id}` (datos, suscripción, últimos eventos)
- `/Admin/Planes`
- `/Admin/Ajustes` (con historial)

Siguen el patrón de `PortalPage`: pedido, aviso y redirección. `ReadOnlySubscriptionFilter` no afecta a `/Admin`, porque no hay cliente en la sesión. Mismo CSS y pensadas para celular.

## Risks / Trade-offs

- [Un email en `Admin:Emails` da acceso a todos los clientes] → Mitigación: la lista vive en la configuración del ambiente y no en el repo de prod, y cada acción queda auditada con el usuario. Hasta que exista Entra External ID, en prod la identidad depende del ingreso que se implemente; el ingreso de desarrollo no existe fuera de Development.
- [Dos tablas de auditoría (`audit_event` por cliente y `platform_audit_event` global)] → Hay que mirar las dos para ver todo lo que hizo un administrador. Es aceptable: la pantalla de cada cliente muestra la suya, y la de ajustes y planes, la global.
- [Bajar las unidades contratadas por debajo de las activas] → Es lo acordado: no toca las existentes y solo bloquea altas. La pantalla lo avisa.
- [`GRANT INSERT` en cuentas y membresías al rol de administración] → El rol ya podía leer todo. El portal y el job no cambian. Se cubre con tests de permisos.

## Migration Plan

Publicar el `.sqlproj`: tabla nueva sin RLS (no recrea ninguna security policy), permisos, cuerpo nuevo del trigger y seed de dev. Después, desplegar el portal con `Admin:Emails` configurado. Sin la lista, nadie entra a `/admin` y el resto del portal sigue igual.
