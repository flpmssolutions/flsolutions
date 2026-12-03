# Tasks

## 1. Base de datos

- [x] 1.1 Tabla global `ops.platform_audit_event` (sin `tenant_id` ni RLS) con trigger `INSTEAD OF UPDATE, DELETE` que rechaza cambios; `INSERT`/`SELECT` para `platform_admin` y nada para el resto (D8). Agregarla a la lista de tablas globales de `test_schema_rules` (delta de `tenant-isolation`); tests tSQLt: el admin inserta y lee, el portal y el job no la leen, nadie la modifica ni la borra
- [x] 1.2 `GRANT INSERT` en `ops.user_account` y `ops.tenant_membership` y `GRANT UPDATE` en `ops.platform_setting` a `platform_admin` (D5, D8); tests tSQLt: el admin puede, el portal y el job siguen sin poder, y el admin no tiene `DELETE` en ninguna tabla de `ops`
- [x] 1.3 `tr_subscription_audit` con unidades contratadas, fin de la prueba y nota en los detalles (D6); test tSQLt que cambia las unidades y encuentra el valor anterior y el nuevo en el evento
- [x] 1.4 `Scripts/Seed.DevPlatformAdmin.sql` (solo dev, idempotente) con `soporte@fl.test` sin membresías (D2); publicarlo en `FLSolutions` y `FLSolutions_Test` y verificar que la cuenta existe en las dos
- [x] 1.5 `Run-Tests.ps1 -Database FLSolutions_Test` en verde y `DeployReport` sin cambios pendientes

## 2. Acceso y conexión

- [x] 2.1 `OpenAdminAsync(int? userAccountId)` fija `user_id` en la sesión (D4); test de integración: un cambio de suscripción hecho con el usuario queda auditado con ese `actor_user_account_id`
- [x] 2.2 `Admin:Emails`, `AdminActor` y la política `PlatformAdmin` sobre `/Admin`; el middleware exceptúa `/Admin`; el menú y `/Cuenta/Cliente` muestran "Administración" solo a quien está en la lista (D1, D3); tests de páginas: soporte entra sin cliente, Ana es rechazada en GET y POST, con la lista vacía nadie entra

## 3. Servicios de administración (Core/Admin)

- [x] 3.1 `TenantAdminService`: lista de clientes con suscripción y unidades, detalle, y alta en una transacción con primer administrador nuevo o existente (D5); tests de integración: alta con email nuevo, con email existente, nombre repetido, Moneda 1 = Moneda 2, plan desactivado, email inválido (sin cambios en ninguno de los rechazos), eventos de auditoría con el usuario
- [x] 3.2 `SubscriptionAdminService`: estado, plan, unidades, fin de la prueba y nota, con las reglas de D6; tests de integración: suspender deja al cliente en solo lectura en el portal y reactivar lo devuelve, "en prueba" sin fecha se rechaza, plan desactivado se rechaza salvo el actual, unidades por debajo de las activas se guardan y bloquean el alta de unidades
- [x] 3.3 `PlanAdminService`: lista, alta y edición con auditoría de plataforma (D7); tests de integración: código repetido, desactivar un plan en uso no cambia al cliente y lo saca de los disponibles, cada cambio deja su evento
- [x] 3.4 `PlatformSettingCatalog` y `SettingsAdminService` con validación y auditoría de plataforma (D8); tests: valores inválidos rechazados sin cambios, `guest_min_group_size` rechazado, la URL guardada habilita el botón del tablero en el inicio de un cliente
- [x] 3.5 `AuditQueryService`: últimos 200 eventos de un cliente y de la plataforma (D9); test: los eventos de un cliente no traen los de otro

## 4. Pantallas

- [x] 4.1 `/Admin`: lista de clientes con estado, plan y unidades activas sobre contratadas
- [x] 4.2 `/Admin/Cliente/Nuevo`: formulario de alta
- [x] 4.3 `/Admin/Cliente/{id}`: datos del cliente, formulario de suscripción y últimos eventos de auditoría
- [x] 4.4 `/Admin/Planes` y `/Admin/Ajustes` (con el historial de la auditoría de plataforma; el umbral de privacidad sin campo editable)
- [x] 4.5 Tests de páginas: alta completa desde el formulario, suspender desde la pantalla y ver al cliente en solo lectura, ningún formulario de borrado
- [x] 4.6 Revisión visual en 1280 px y en 390 px de las cinco pantallas

## 5. Integración y documentación

- [ ] 5.1 Prueba manual de punta a punta en dev: entrar como soporte, crear un cliente con un plan nuevo, entrar como su administrador invitado, suspenderlo desde la administración y ver el portal en solo lectura, cargar la URL del tablero y ver el botón habilitado
- [x] 5.2 `CLAUDE.md` (decisiones vigentes del portal: administración interna, `Admin:Emails`, auditoría de plataforma) y entrada en `NOVEDADES.md`
- [x] 5.3 `dotnet build FLSolutions.sln`, tSQLt y `dotnet test` en verde

## Workflow follow-up

- Subir la rama y abrir el pull request contra `main` cuando el usuario apruebe la prueba manual; después, archivar el cambio.
