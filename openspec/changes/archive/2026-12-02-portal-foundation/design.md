# Design

## Context

Prioridades del proyecto, en orden: importación repetible, KPIs correctos y cero fuga de datos entre clientes. El portal es la primera pieza que pone esos datos frente a un usuario, así que el diseño gira alrededor de no poder mostrar datos de otro cliente aunque haya un error en una página.

La instancia de dev (`.\SQLEXPRESS`) acepta solo autenticación de Windows y quien desarrolla es `sysadmin` y `db_owner`. El predicado de RLS deja pasar a `db_owner`, así que una app conectada "así nomás" vería todos los clientes sin que ningún test lo note.

## Goals / Non-Goals

- **Sí:** que el portal corra en dev con los mismos permisos que en prod; que el cliente se resuelva siempre en el servidor; que los números del inicio coincidan con los de Power BI.
- **No:** Entra External ID, pantallas de escritura, caché, JavaScript de cliente.

## Decisions

### D1. Tres identidades de base, una por rol
`DbRole.Portal`, `DbRole.Job` y `DbRole.Admin`, cada una con su cadena de conexión (`Database:<Rol>:ConnectionString`). El código pide una conexión por rol a `IDbSessionFactory`; no existe una conexión "genérica".

### D2. En dev, `EXECUTE AS USER` con cookie
`Seed.DevPrincipals.sql` crea `dev_portal`, `dev_job` y `dev_admin` (usuarios sin login, cada uno en su rol). Con `Database:<Rol>:ExecuteAsUser` configurado, la app conecta con Windows y cambia de identidad.
- Se usa `WITH COOKIE`: un `REVERT` sin el cookie no devuelve la conexión a la identidad de Windows.
- Al cerrar la sesión se revierte con el cookie, porque una conexión que vuelve al pool impersonada falla al reutilizarse.
- El `EXECUTE AS` va como lote sin parámetros (dentro de `sp_executesql` se revierte al terminar el lote). Por eso el nombre se valida contra `^[A-Za-z0-9_]{1,100}$` antes de usarlo.
- En prod `ExecuteAsUser` queda vacío: la conexión ya entra con la identidad administrada del rol.
- *Alternativa descartada:* habilitar autenticación mixta y crear logins con contraseña. Obliga a cambiar la configuración del servidor de cada PC y a guardar contraseñas.

### D3. Comprobación de identidad al arrancar
`DbIdentityCheck` (servicio de arranque) abre una conexión por rol y falla si `IS_MEMBER('db_owner') = 1`, si `IS_SRVROLEMEMBER('sysadmin') = 1` o si la identidad no pertenece al rol esperado. La app no arranca mal configurada.

### D4. Usuario y cliente en `SESSION_CONTEXT`, solo lectura
`user_id` y `tenant_id` se fijan con `@read_only = 1` al abrir la conexión. El pool los limpia al reutilizarla (`sp_reset_connection`).

### D5. El cliente viaja en la cookie, pero se verifica en cada pedido
La cookie de sesión (firmada) lleva el usuario y el cliente elegido. `TenantContextMiddleware` vuelve a consultar en cada pedido que la membresía, el usuario y el cliente sigan activos (`ITenantAccessService.GetAsync`). Si no, quita el cliente de la cookie y manda a elegir de nuevo. Cuesta una consulta por pedido; a cambio, dar de baja a un usuario tiene efecto inmediato.

Para listar los clientes de un usuario se abre una conexión con solo `user_id` (el RLS deja ver las membresías propias) y después una por cliente para leer su nombre, que solo es visible con ese cliente en la sesión.

### D6. Ingreso de desarrollo detrás de una interfaz que solo existe en Development
`IDevLoginDirectory` se registra únicamente si `IsDevelopment()`. La página de ingreso lo pide como servicio opcional: fuera de Development no hay lista de usuarios y el `POST` responde 404. La lista se lee con la identidad de administración porque el portal no puede ver usuarios sin un cliente en la sesión.

Pendiente para el cambio de Entra: un procedimiento que resuelva `user_account` por `entra_object_id`/email antes de tener `user_id` en la sesión.

### D7. Solo lectura por suscripción suspendida: filtro global
`ReadOnlySubscriptionFilter` (filtro de página global) rechaza todo pedido que no sea `GET`/`HEAD` cuando la suscripción está suspendida, salvo las páginas de `/Cuenta`. Las páginas que se agreguen quedan cubiertas sin hacer nada.

### D8. El inicio lee `bi.kpi_daily`
Se le da `SELECT` sobre esa vista a `app_portal` y el inicio usa `lodging_revenue_1` (Moneda 1, cotización oficial del día de cada noche), lo mismo que Power BI muestra al abrir. El RLS de las tablas de base sigue aplicando al portal a través de la vista. Las demás vistas de `bi` siguen vedadas (`bi.user_tenant` tiene los emails de todos los clientes).

Los días se suman en C# (`HomeKpis.Build`): son unas 430 filas por propiedad y así las reglas de período quedan cubiertas por tests unitarios.
- Mes en curso: del 1 hasta ayer, contra los mismos días del mes anterior (sin pasarse de su último día).
- Último mes cerrado contra el mismo mes del año pasado.
- "Hoy" es el de cada propiedad (su zona horaria).
- Si algún día tiene ingreso sin cotización, el ingreso del período queda sin dato en lugar de sumar de menos.
- Un período sin noches disponibles no se muestra ni se usa para comparar.

### D9. Alertas con umbrales en `ops.platform_setting`
`alert_days_without_upload` (7), `alert_estimated_nights_pct` (30), `alert_unit_idle_days` (60) y `powerbi_report_url` (vacío). El `MERGE` del seed no pisa el valor si la clave ya existe.

### D10. Base aparte para los tests de integración
Los tests de .NET usan `FLSolutions_Test` (variables `FLS_TEST_SERVER` / `FLS_TEST_DATABASE`). Algunos cambian filas compartidas (suspender un cliente, desactivar una membresía) y las restauran; por eso corren en una sola colección sin paralelismo y no tocan la base que lee Power BI.

## Risks / Trade-offs

- **Una consulta extra por pedido (D5).** Aceptable a esta escala; si pesa, se cachea unos segundos.
- **El ingreso de desarrollo es una puerta sin contraseña.** Mitigado por D6 y cubierto por un test que levanta el portal en Production.
- **`bi.kpi_daily` calcula cuatro conversiones por fila y el inicio usa una.** Si se nota, se agrega una vista propia del portal.
