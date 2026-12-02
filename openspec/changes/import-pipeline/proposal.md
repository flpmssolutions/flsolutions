# Proposal

## Why

La base ya tiene el modelo, el aislamiento entre tenants y la zona de espera (`staging.reservation`), pero ningún proceso lleva las filas importadas hasta `analytics` ni calcula los KPIs. Hoy las tablas `kpi_*` están vacías y los datos sintéticos se insertan a mano directamente en `analytics`, así que no se puede construir el tablero de Power BI ni probar que una importación sea repetible. Este change cubre la parte de la ingesta que no depende del formato de cada canal, y por eso se puede hacer antes de tener archivos reales de Airbnb o Booking.

## What Changes

- **Validación de una carga** sobre las filas de staging: datos obligatorios, rango de fechas, estado dentro del catálogo, moneda, unidad reconocida y filas repetidas en el mismo archivo. Cada fila rechazada queda en `upload_row_error` con un mensaje seguro.
- **Correspondencia entre la unidad informada por la fuente y la unidad configurada** (nueva tabla `ops.unit_source_ref`). El nombre del anuncio en Airbnb o Booking casi nunca coincide con el nombre de la unidad en el portal.
- **Integración en `analytics`**:
  - Alta o actualización de cada reserva por su ID de origen, sin borrar nunca las reservas que no vienen en el archivo.
  - Historial de estados con origen "archivo".
  - Perfil mínimo del huésped.
  - Noches con montos separados, repartidos y marcados como estimados cuando la fuente trae solo el total.
  - Disponibilidad diaria por unidad.
  - Estado efectivo recalculado al terminar.
- **Cierre de la carga** en *completada*, *completada con observaciones* o *fallida*, con totales de filas leídas, aceptadas, rechazadas y duplicadas, y cada transición auditada.
- **Cálculo de KPIs** diarios y mensuales por propiedad y por canal, guardando numeradores y denominadores, para un rango de fechas. Se recalcula después de cada carga y queda listo para el job nocturno.
- **Solo el job ejecuta el proceso de carga y el cálculo de KPIs.** El rol del portal no puede ejecutarlos.
- **Datos sintéticos de dev generados a través del mismo proceso**, con unos 12 meses de historia y 3 de reservas futuras por tenant, para que Power BI Desktop tenga datos con los que armar el tablero. **BREAKING (solo dev):** hay que borrar la base de dev y volver a publicar para regenerarlos.

Fuera de este change: lectura de archivos CSV/XLSX, Blob Storage, pantalla de mapeo y API (todo eso es la parte .NET). Tampoco entran pagos, ajustes, snapshots ni pickup/pace (fase posterior según `CLAUDE.md`), ni la actualización del dataset de Power BI desde la API.

## Capabilities

### New Capabilities
- `import-processing`: validación de las filas de una carga, correspondencia de unidades de origen, integración idempotente en `analytics` (reserva, historial, perfil de huésped, noches, disponibilidad) y cierre de la carga con sus totales.
- `kpi-calculation`: definición y cálculo de los KPIs diarios y mensuales por propiedad y por canal a partir de noches, disponibilidad y reservas, con reglas de denominador, moneda de reporte y versión de cálculo.

### Modified Capabilities
- `tenant-isolation`: el requisito "Datos sintéticos de dos tenants en dev" pasa a exigir que esos datos se carguen con el proceso de importación, cubran un período suficiente para el tablero y tengan los KPIs calculados.

## Impact

- **Base de datos** (`database/FLSolutions.Database/`):
  - Procedimientos nuevos en `analytics` para validar, importar, recalcular noches y disponibilidad, y calcular KPIs.
  - Tabla nueva `ops.unit_source_ref` con su RLS.
  - Códigos nuevos en el catálogo de errores de carga.
  - Permisos (`DENY EXECUTE` al portal sobre los procedimientos de proceso).
  - `Seed.DevData.sql` reescrito.
- **Tests** (`database/FLSolutions.Database.Tests/`): clases tSQLt nuevas para validación, integración, idempotencia, disponibilidad y KPIs, más los ajustes en las pruebas de aislamiento.
- **Power BI**: las vistas `bi.kpi_*` existentes pasan a tener datos. No cambia su forma.
- **Futuro código .NET**: la API va a llenar staging, dejar la carga en "validando" y llamar a los procedimientos. El contrato queda definido acá.
- **`CLAUDE.md`**: se documentan las reglas de KPIs y reparto que se decidan en este change.
