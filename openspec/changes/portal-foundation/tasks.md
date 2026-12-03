# Tasks

## 1. Base de datos

- [x] 1.1 `Scripts/Seed.DevPrincipals.sql` con `dev_portal`, `dev_job` y `dev_admin` (solo dev), incluido desde el post-deploy (D2)
- [x] 1.2 Ajustes `powerbi_report_url`, `alert_days_without_upload`, `alert_estimated_nights_pct` y `alert_unit_idle_days` en `Seed.Catalogs.sql` (D9)
- [x] 1.3 `GRANT SELECT` de `bi.kpi_daily` a `app_portal` (D8)
- [x] 1.4 Clase tSQLt `test_portal_access`: el portal lee `bi.kpi_daily` solo de su tenant, nada sin tenant, no lee las demás vistas de `bi`, y existen los ajustes; suite completa en verde sobre una base recién publicada

## 2. Solución y acceso a datos

- [x] 2.1 `FLSolutions.sln` con `FLSolutions.Core`, `FLSolutions.Portal` y `FLSolutions.Tests`
- [x] 2.2 `IDbSessionFactory` / `DbSession`: conexión por rol, `SESSION_CONTEXT` de solo lectura, `EXECUTE AS USER` con cookie y reversión al cerrar (D1, D2, D4)
- [x] 2.3 `DbIdentityCheck` al arrancar (D3)
- [x] 2.4 `ITenantAccessService`: clientes de un usuario y acceso a uno (D5)
- [x] 2.5 Tests de integración de conexión: identidades, sin cliente, con cliente, reutilización del pool, cambio de cliente rechazado, `REVERT`, proceso de cargas vedado

## 3. Ingreso y cliente

- [x] 3.1 Cookie de sesión, política por defecto con sesión obligatoria y política `TenantAdmin`
- [x] 3.2 `TenantContextMiddleware`: verificación de la membresía en cada pedido (D5)
- [x] 3.3 Ingreso de desarrollo solo en Development (D6), elección de cliente y salir
- [x] 3.4 `ReadOnlySubscriptionFilter` y aviso de suspensión (D7)
- [x] 3.5 Tests del portal en memoria: sin sesión, Ana, cliente ajeno, Carla, membresía revocada, suspensión, salir, ingreso en Production

## 4. Inicio y glosario

- [x] 4.1 `HomePeriods` y `HomeKpis.Build` con sus tests unitarios (D8)
- [x] 4.2 `HomeService`: propiedades, KPIs desde `bi.kpi_daily`, último resumen y URL del tablero
- [x] 4.3 Las cinco alertas (`AlertQueries`) con umbrales de `platform_setting` (D9)
- [x] 4.4 Página de inicio: tarjetas, filtro de propiedad, alertas, botón del tablero, resumen
- [x] 4.5 Glosario de indicadores
- [x] 4.6 Tests: coincidencia con `bi.kpi_daily`, propiedad ajena ignorada, alertas del seed, URL del tablero, glosario

## 5. Aspecto

- [x] 5.1 Layout y `site.css` con los colores de `FLCoral.json`, menú para celular sin JavaScript, es-AR
- [x] 5.2 Revisión visual del inicio en 1280 px y en 390 px

## 6. Cierre

- [x] 6.1 `CLAUDE.md` y `NOVEDADES.md`
- [x] 6.2 `dotnet build`, tSQLt y `dotnet test` en verde
