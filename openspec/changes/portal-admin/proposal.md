# Proposal

## Why

Hoy dar de alta un piloto, suspender a un cliente que no pagó o cargar la URL del tablero se hace por SQL, con la identidad de dueño de la base. Eso no escala a los pilotos del mes 3 y saltea la auditoría que exige el proyecto. Es el último de los cuatro cambios del portal: una pantalla interna para el equipo de FL que hace todo eso con la identidad de administración (`platform_admin`), dejando registro de cada acción.

## What Changes

- **Acceso** (`/admin`): solo para las cuentas cuyo email está en la lista de la configuración (`Admin:Emails`). Entran con el mismo ingreso que los clientes (en dev, el ingreso de desarrollo con una cuenta sintética `soporte@fl.test`). No necesitan ser miembros de ningún cliente. Todo lo que hacen usa `DbRole.Admin` con su usuario en la sesión, para que la auditoría sepa quién fue.
- **Clientes**: lista de todos los clientes con su suscripción (estado, plan, unidades en uso y contratadas, fin de la prueba).
- **Alta de clientes**: nombre, país, moneda base, Moneda 1/2, plan, estado inicial (en prueba hasta tal fecha, o activa) y el email del primer administrador, que queda invitado (cuenta nueva sin Entra o cuenta existente). Todo en una transacción.
- **Suscripción**: cambiar estado (en prueba / activa / suspendida), plan, unidades contratadas, fin de la prueba y una nota interna. Suspender pone al cliente en solo lectura (ya implementado en el portal).
- **Planes**: lista, alta y edición (nombre, tope de unidades, activo). Hoy en prod no existe ningún plan y sin plan no se puede dar de alta un cliente.
- **Ajustes de la plataforma**: editar los valores de `ops.platform_setting` (URL del tablero, umbrales de las alertas) con validación por tipo. El umbral de privacidad de huéspedes (`guest_min_group_size`) se muestra pero **no** se edita desde la pantalla, por la decisión vigente de no bajarlo.
- **Auditoría**: los últimos eventos de `ops.audit_event` de cada cliente, solo lectura. Los cambios de ajustes y de planes, que no son de ningún cliente, quedan en una auditoría de plataforma propia.
- **Nada se borra:** clientes, planes y membresías no se eliminan.

## Capabilities

### New Capabilities
- `platform-admin`: administración interna de FL: clientes, suscripciones, planes, ajustes de plataforma y consulta de auditoría, con acceso restringido y auditado.

### Modified Capabilities
- `tenant-isolation`: la auditoría de plataforma se suma a la lista de tablas globales sin `tenant_id`. El requisito "Acceso de administración de plataforma" ya cubre que el rol modifique clientes y suscripciones con auditoría y no cambia.

## Impact

- **Base:** `GRANT` a `platform_admin` de `INSERT` en `ops.user_account` y `ops.tenant_membership` (primer administrador del cliente nuevo) y de `UPDATE` en `ops.platform_setting`; tabla global nueva `ops.platform_audit_event` (sin RLS, como la configuración; solo se agregan filas); cuerpo de `tr_subscription_audit` con más detalles; cuenta sintética `soporte@fl.test` en un script de seed de dev nuevo. Tests tSQLt en una clase nueva.
- **Código:** `FLSolutions.Core/Admin` (servicios de clientes, planes, ajustes y auditoría), páginas `/Admin/*` con la política `PlatformAdmin`, el middleware deja pasar `/Admin` sin cliente elegido, `IDbSessionFactory.OpenAdminAsync` recibe el usuario.
- **Fuera de alcance:** "ver como el cliente" (soporte dentro de los datos de un cliente), desactivar un cliente entero (`tenant.status_code`), cobro y facturación, envío del mail de invitación, y el ingreso con Entra External ID.
