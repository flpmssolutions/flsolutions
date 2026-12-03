# Proposal

## Why

La base, la ingesta, los KPIs y el reporte de Power BI ya existen, pero no hay nada que un cliente pueda abrir en el navegador. Este es el primero de cuatro cambios que construyen el portal completo de `CLAUDE.md` (`portal-foundation` → `portal-config` → `portal-uploads` → `portal-admin`). Deja la base sobre la que se apoyan los otros tres: la solución .NET, la forma de conectarse a la base sin saltear el RLS, el ingreso, la elección de cliente y el inicio.

## What Changes

- Solución .NET 9: `src/FLSolutions.Core` (acceso a datos y reglas), `src/FLSolutions.Portal` (Razor Pages) y `tests/FLSolutions.Tests` (xUnit).
- **Conexión a la base por rol** (`app_portal`, `app_job`, `platform_admin`) con el usuario y el cliente fijados en `SESSION_CONTEXT` como solo lectura. En dev, donde quien desarrolla es `db_owner`, la app cambia de identidad con `EXECUTE AS USER` a usuarios sin login (`dev_portal`, `dev_job`, `dev_admin`). Al arrancar, la app se niega a funcionar si alguna identidad es `db_owner` o `sysadmin`.
- **Ingreso de desarrollo** (elegir un usuario de prueba), que solo existe en el ambiente Development. Entra External ID queda para un cambio aparte.
- **Elección de cliente** para usuarios con varios, y verificación de la membresía activa en cada pedido.
- **Suscripción suspendida ⇒ solo lectura**, forzado en el servidor para todos los formularios.
- **Inicio**: tarjetas de número (ocupación, ADR, RevPAR, ingresos, reservas nuevas) en la Moneda 1 del cliente, con dos comparaciones; cinco alertas de calidad de datos; último resumen de IA si existe; botón "Ver mi tablero completo". Sin gráficos.
- **Glosario** de indicadores con fórmula y ejemplo (texto fijo).
- Aspecto del reporte de Power BI (gris claro, tarjetas blancas, coral), CSS propio, pensado para celular, en español es-AR.

## Capabilities

### New Capabilities
- `portal-access`: ingreso, elección de cliente, aislamiento entre clientes a través del portal y modo solo lectura.
- `portal-home`: inicio con indicadores, alertas de calidad de datos, glosario y acceso al tablero.

## Impact

- **Código nuevo:** `FLSolutions.sln`, `src/`, `tests/`.
- **Base:** `Scripts/Seed.DevPrincipals.sql` (usuarios de dev, solo `DeployEnvironment=dev`), cuatro ajustes nuevos en `ops.platform_setting` y `GRANT SELECT` de `bi.kpi_daily` a `app_portal`. Clase tSQLt nueva `test_portal_access`.
- **Tests de integración:** corren contra una base aparte, `FLSolutions_Test`, para no ensuciar la que lee Power BI.
- **Fuera de alcance:** Entra External ID, pantallas de configuración, cargas y administración (los tres cambios siguientes), generación de resúmenes con IA y envío de mails.
