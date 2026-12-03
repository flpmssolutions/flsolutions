# Proposal

## Why

El repositorio no tiene base de datos y todo el roadmap (ingesta del mes 2, KPIs, Power BI, portal) depende de ella. El mes 1 exige un "modelo SQL Server con RLS" con aislamiento entre clientes probado desde el primer día, porque compartir una sola base entre todos los clientes solo es aceptable si la base misma impide la fuga de datos.

## What Changes

- Se crea un SQL Database Project (`.sqlproj`, SDK-style) desplegable con DacFx, con los esquemas `ops`, `analytics`, `staging`, `security` (RLS) y `bi` (solo vistas para Power BI).
- Se crean las tablas del modelo operativo (`ops`): tenants, planes, suscripciones, configuración de plataforma, usuarios y membresías, propiedades, tipos de unidad, unidades, fuentes de datos (catálogo global), mapeos versionados, cargas, historial de estados de carga, errores por fila, auditoría, configuración de reportes, plantillas de prompt y resúmenes de IA.
- Se crean las tablas analíticas del MVP (`analytics`): `reservation`, `reservation_status_history`, `reservation_night`, `unit_availability_daily`, `guest_profile`, `fx_rate_daily`, `kpi_daily`, `kpi_monthly`, `kpi_channel_daily`, `kpi_channel_monthly`; y la zona de espera `staging.reservation`.
- Catálogos con datos iniciales: 12 estados de carga con su grupo de UI, 5 estados de reserva (`confirmed`, `in_house`, `completed`, `cancelled`, `no_show`), 5 estados de disponibilidad, tipos de cotización y tipos de fuente.
- Row-Level Security por `tenant_id` mediante `SESSION_CONTEXT`, FKs compuestas con `tenant_id` en todas las relaciones entre tablas de clientes, y roles de base separados (portal, job, lector de Power BI, admin de plataforma) sin `db_owner`.
- Vista `bi.user_tenant` (email → tenant_id) y vistas agregadas en el esquema `bi` para Power BI, sin datos individuales de huéspedes.
- Stored procedure que deriva el estado efectivo de las reservas por fechas (`in_house` / `completed`) y registra cada cambio automático en el historial con origen "sistema".
- Pruebas tSQLt de aislamiento entre tenants y de la derivación de estados, y script de datos sintéticos con dos tenants distinguibles (solo en dev).
- **Fuera de este change:** tablas de fase posterior (`reservation_payment`, `reservation_adjustment`, `reservation_snapshot`, `unit_block`); stored procedures de transformación staging → analytics y cálculo de KPIs (change siguiente); solución .NET, portal y pipelines de CI.

## Capabilities

### New Capabilities
- `tenant-isolation`: separación de datos entre clientes dentro de una base compartida: RLS, contexto de sesión, FKs compuestas, roles de acceso, accesos especiales (job, admin, Power BI) y vista `user_tenant`.
- `import-tracking`: registro de cada carga de archivo: estados (12 internos agrupados para la UI), transiciones auditadas, errores por fila, zona de espera y procedencia de cada registro.
- `reservation-lifecycle`: identidad de las reservas por ID de origen, catálogo de estados, historial de cambios y derivación automática del estado efectivo por fechas.
- `analytics-facts`: almacenamiento de noches de estadía, disponibilidad diaria por unidad, tipos de cambio y KPIs en sus dos granularidades (propiedad y propiedad × canal).
- `guest-data-privacy`: qué datos de huéspedes se pueden guardar y cómo se exponen (sin identificadores directos, sin datos individuales hacia Power BI).

### Modified Capabilities
<!-- Ninguna: no existen specs previas. -->

## Impact

- Código nuevo: `database/FLSolutions.Database/` (proyecto de base) y `database/FLSolutions.Database.Tests/` (tSQLt, solo dev/CI).
- Herramientas: requiere .NET SDK (presente: 9.0) y `sqlpackage` como herramienta de dotnet (no instalado aún). En dev se despliega contra la instancia local de SQL Server.
- Habilita el change siguiente (stored procedures de ingesta y KPIs) y el modelo de Power BI del mes 2.
- `CLAUDE.md` gana la sección **Comandos** con build, deploy local y ejecución de tSQLt.
