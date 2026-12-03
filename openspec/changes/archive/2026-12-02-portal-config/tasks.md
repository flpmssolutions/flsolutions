# Tasks

## 1. Base de datos

- [x] 1.1 `ops.user_account.entra_object_id` acepta `NULL`; unicidad con índice filtrado (D4)
- [x] 1.2 Tabla `ops.recalc_request` con RLS en `policy_ops` y `UPDATE` para `app_job` (D3)
- [x] 1.3 Procedimiento `ops.usp_membership_invite` (D4)
- [x] 1.4 Clase tSQLt `test_portal_config` (invitación: email nuevo, email de otro cliente, administrador ajeno, miembro, reactivación; cuentas sin Entra; pedidos de recálculo); suite completa en verde

## 2. Reglas

- [x] 2.1 `OpResult`, `Audit` y `Recalc`
- [x] 2.2 `PropertyService`: propiedades, unidades, tope de unidades contratadas, anuncios (D1, D6, D7, D8)
- [x] 2.3 `UserService`: listado, invitación, rol, estado y regla del último administrador (D5)
- [x] 2.4 `PreferencesService`: resumen por usuario y monedas de la cuenta
- [x] 2.5 Registro del ingreso (`last_login_at_utc`) para sacar el estado pendiente

## 3. Pantallas

- [x] 3.1 `/Configuracion` (propiedades y alta) y `/Configuracion/Propiedad/{id}` (datos, unidades, anuncios)
- [x] 3.2 `/Configuracion/Usuarios`
- [x] 3.3 `/Preferencias`
- [x] 3.4 Política `TenantAdmin` sobre `/Configuracion`, menú según rol y avisos después de guardar (D2)
- [x] 3.5 Revisión visual en 1280 px y en 390 px

## 4. Tests

- [x] 4.1 Servicios: aislamiento entre clientes, reglas de negocio y auditoría
- [x] 4.2 Páginas: miembro rechazado, propiedad ajena 404, tope de unidades, alta completa, cliente suspendido, último administrador
- [x] 4.3 `TestDb.ResetAsync`: cada test arranca y termina con los datos del seed

## 5. Cierre

- [x] 5.1 `CLAUDE.md` y `NOVEDADES.md`
- [x] 5.2 `dotnet build`, tSQLt y `dotnet test` en verde
