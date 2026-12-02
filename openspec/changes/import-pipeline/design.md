# Design

## Context

Ver `proposal.md` (Why). Estado actual relevante:

- `staging.reservation` ya tiene columnas canónicas, `row_hash`, `validation_status` (`pending` | `valid` | `invalid` | `integrated`) y `property_id`/`unit_id` "resueltos durante la validación". El lector .NET (futuro) llena staging y traduce el estado del canal a `status_code`.
- `analytics.reservation`, `reservation_night`, `unit_availability_daily`, `guest_profile`, `kpi_*` existen con sus constraints. Ningún procedimiento los alimenta, salvo `usp_reservation_refresh_effective_status`.
- RLS por `SESSION_CONTEXT('tenant_id')`. `db_owner` pasa el predicado (deploy y `EXECUTE AS OWNER`).
- `app_job` tiene escritura en `analytics` y `staging`, `UPDATE` en `ops.upload_batch` e `INSERT` en `ops.upload_row_error`. `app_portal` tiene `EXECUTE` sobre los esquemas `ops` y `analytics`.
- El trigger `tr_upload_batch_status_history` audita cada cambio de `status_code` (actor = `SESSION_CONTEXT('user_id')` o "system").
- tSQLt no puede usar `FakeTable` sobre tablas con RLS: los tests usan tablas reales dentro de la transacción del test.

## Goals / Non-Goals

**Goals:**
- Un contrato SQL estable para la futura API: llenar staging → `validating` → `usp_upload_validate` → `usp_upload_import`.
- Que todo lo derivado (noches, disponibilidad, KPIs) se pueda regenerar desde las reservas sin perder nada.
- Que Power BI Desktop tenga, en dev, KPIs de 15 meses por tenant.

**Non-Goals:**
- Rendimiento a gran escala: volúmenes de piloto (miles de reservas por tenant). Sin particionado ni procesamiento por lotes.
- Penalidades de no-show o cancelación como KPI (ver Open Questions).
- Bloqueos importados desde archivo: la tabla los admite (`status_source = 'file'`), pero ninguna fuente los trae todavía.
- Job nocturno en Container Apps: solo se deja el procedimiento que llamará.

## Decisions

### D1. Procedimientos y su contrato

Todos en `analytics`, sin parámetro de tenant: el tenant sale de `SESSION_CONTEXT('tenant_id')` y cada procedimiento falla (`THROW`) si es `NULL`. Además filtran explícitamente por ese tenant, aunque el RLS ya lo haga, porque el seed corre como `db_owner` y vería todo.

| Procedimiento | Entrada | Hace |
|---|---|---|
| `usp_upload_validate @upload_id` | carga en `validating` | Valida staging, escribe `upload_row_error` y deja la carga en `ready_to_import` o en `failed` |
| `usp_upload_import @upload_id` | carga en `ready_to_import` | `processing` → integración → noches → disponibilidad → estados → KPIs → `completed` o `completed_with_warnings` |
| `usp_reservation_rebuild_nights @reservation_ids` | lista de reservas (TVP) | Regenera noches (D5) |
| `usp_unit_availability_rebuild @unit_ids, @from, @to` | unidades y rango | Recalcula disponibilidad derivada (D6) |
| `usp_kpi_refresh @from_date, @to_date` | rango | Reemplaza `kpi_daily`, `kpi_channel_daily` y los meses tocados de `kpi_monthly` y `kpi_channel_monthly` (D7) |

- Las listas se pasan con un tipo tabla `analytics.id_list` (`id INT PRIMARY KEY`). Los procedimientos internos no los llama la API.
- **Alternativa descartada:** un solo `usp_upload_process` que valide e importe de una vez. Separarlos respeta los 12 estados (validando → lista para importar → procesando) y deja lugar a "requiere confirmación" si la UI quiere mostrar errores antes de importar.
- **Alternativa descartada:** recibir `@tenant_id` por parámetro. Contradice "el tenant se resuelve en el servidor" y abriría la puerta a que un llamador pase otro tenant.

### D2. Transacciones y fallos

- `usp_upload_validate`: una transacción. Si falla, la carga queda en `validating` y el error sube al llamador. Validar es repetible: primero borra los errores previos de esa carga y vuelve las filas a `pending`.
- `usp_upload_import`: el paso a `processing` se confirma solo, en su propia transacción. La integración completa (reservas, historial, perfiles, noches, disponibilidad, estados y KPIs) va en **una** transacción con `XACT_ABORT ON` y `TRY/CATCH`. En el `CATCH`: `ROLLBACK`, después en otra transacción la carga pasa a `failed` con `error_code = 'processing_error'`, y se relanza el error para que el job lo registre.
- Los KPIs van dentro de la misma transacción: una carga "completada" nunca deja KPIs desactualizados.

### D3. Validación

Orden de los chequeos (el primero que falla gana para la columna; una fila puede tener varios errores en columnas distintas):

1. Obligatorios: `source_reservation_id`, `check_in`, `check_out`, `currency` → `missing_required_value`.
2. `check_out <= check_in` → `invalid_date_range`.
3. `currency` que no son tres letras A–Z → `invalid_currency`.
4. Montos negativos → `invalid_amount`.
5. `status_code` nulo o fuera de `analytics.reservation_status` → `unknown_status`.
6. Unidad: `ops.unit_source_ref` (tenant, fuente, referencia) → si no, `ops.unit.name` activa del tenant con comparación sin mayúsculas (la intercalación de la base es CI) → si no, `unknown_unit`.
7. Cotización (D8) cuando la moneda difiere de la de la propiedad → `missing_fx_rate`.
8. Duplicados en el archivo, solo entre filas que pasaron todo lo anterior: `ROW_NUMBER() OVER (PARTITION BY source_reservation_id ORDER BY source_row_number)`; las que no son la primera → `duplicate_row`.

- Los mensajes salen de `ops.upload_error_code.default_message` y `suggested_action`, nunca de valores de la fila: así son "seguros" por construcción.
- `column_name` guarda el nombre canónico (`check_out`). Mapearlo a la columna del archivo original es tarea del portal, que tiene la versión de mapeo.
- Totales al validar: `rows_read` = filas en staging, `rows_rejected` = filas inválidas no duplicadas, `rows_duplicated` = filas con `duplicate_row`. `rows_accepted` se completa al importar.
- Catálogo: se agregan `missing_fx_rate` (fila) y `processing_error` (carga) a `Seed.Catalogs.sql`.

### D4. Integración de reservas

- `MERGE` no: se usa `UPDATE` + `INSERT` sobre una tabla temporal con las filas válidas. Es más predecible con RLS y triggers, y evita los problemas conocidos de `MERGE` con concurrencia.
- **Sin cambios:** una fila cuyo `row_hash` es igual al de la reserva guardada no toca nada (ni siquiera la procedencia) y cuenta como aceptada.
- **Cambio:** se actualizan todos los campos, la procedencia (`last_upload_id`, `last_source_row_number`, `last_mapping_version_id`, `last_imported_at_utc`), `source_status_code`, y `effective_status_code` con origen `file`. Si el efectivo cambió, va al historial con origen `file` y la carga.
- **Alta:** el historial registra `NULL → estado` con origen `file`.
- La unidad de una reserva puede cambiar en una carga posterior (reasignación): se regeneran sus noches y la disponibilidad de la unidad vieja y de la nueva.
- `guest_profile`: upsert si la fila trae algún dato del huésped. Un `age_band_code` desconocido se guarda `NULL`.
- Después de integrar, se llama a `usp_reservation_refresh_effective_status`. Los cambios que haga (por ejemplo, confirmada vieja → completada) quedan con origen `system`, como pide la spec.

### D5. Noches

- Se borran y regeneran todas las noches de cada reserva creada o modificada. Es más simple y seguro que calcular diferencias, y el volumen por reserva es chico.
- Reservas con efectivo `cancelled` o `no_show` → sin noches. **Decisión del usuario:** no ocupan y no generan ingreso por alojamiento.
- Montos por noche:
  - `nightly_rate_provided = 1`: los montos de staging se interpretan **por noche** y se copian a cada noche (`is_estimated = 0`).
  - Si no: cada monto total (`lodging`, `discount`, `tax`, `commission`) se reparte en partes iguales. `ROUND(total / noches, 2)` en cada noche y la diferencia de redondeo en la última, para que la suma sea exacta al centavo. `is_estimated = 1`, `allocation_method = 'uniform'`. **Decisión del usuario.**
  - Si falta `lodging_amount` pero hay `total_amount`, el alojamiento se toma como `total_amount - tax_amount` (los nulos cuentan como 0). Así se cubre la fuente que trae solo "Precio".
- *Ajuste de implementación:* `analytics.reservation` guarda siempre **totales** y una columna nueva `nightly_amounts_provided`, agregada al final de la tabla porque en el medio DacFx reconstruye la tabla y eso está bloqueado con RLS. Así las noches se pueden regenerar más tarde (por ejemplo, en el job nocturno) sabiendo si son estimadas. Cuando `staging.nightly_rate_provided = 1`, la importación multiplica los montos por noche por la cantidad de noches.
- Las fechas se generan con una tabla de números en línea (CTE con `ROW_NUMBER` sobre `sys.all_objects`, hasta 400 noches). Las estadías más largas se rechazarían como dato improbable; no se espera ninguna en el MVP.

### D6. Disponibilidad

- Calendario por unidad activa: desde el primer día del mes de su primera noche, o desde el mes actual si no tiene noches, hasta el último día del mes 12 meses después de hoy, en la zona horaria de la propiedad.
- `usp_unit_availability_rebuild` para las unidades y el rango dados:
  1. Borra las filas `status_source = 'derived'` del rango.
  2. Inserta `occupied` (con `reservation_id`) donde hay una noche y no hay una fila `file` o `manual`.
  3. Inserta `available` en el resto de los días del calendario sin fila.
- Si una noche cae en un día con bloqueo `manual` o `file`, gana el bloqueo y la inconsistencia queda para un futuro alerta de calidad de datos. Es raro (el canal no vende una noche bloqueada) y no se resuelve en este change.
- *Ajuste de implementación:* la importación reconstruye el **calendario completo** de cada unidad afectada, sin acotarlo al rango de las reservas. Es más simple, cubre el caso en que el calendario se extiende hacia atrás por una reserva vieja y cuesta unos cientos de filas por unidad. Las overbookings (dos reservas en la misma unidad y día) dejan "ocupada" con la reserva de menor ID; el ingreso de ambas se cuenta.
- Rango de KPIs que recalcula la importación: meses completos, desde la fecha más temprana tocada (estadía vieja o nueva, fecha de reserva) hasta la más tardía, incluido hoy.
- Las tablas temporales de los procedimientos usan `COLLATE DATABASE_DEFAULT` en sus columnas de texto: la instancia de dev tiene otra intercalación que la base.

### D7. KPIs (`calc_version = '1'`)

Para cada propiedad del tenant y cada día del rango con filas en `unit_availability_daily`:

| Columna | Regla |
|---|---|
| `nights_available` | unidades del día − `out_of_service` − `owner_block` si `exclude_owner_block_from_availability = 1`. Mantenimiento **cuenta** (decisión del usuario) |
| `nights_occupied`, `nights_owner_block`, `nights_maintenance_block`, `nights_out_of_service` | conteos por estado |
| `lodging_revenue`, `discount_amount`, `tax_amount`, `commission_amount` | suma de noches con `stay_date` = día, convertidas: `monto × COALESCE(fx_rate_used, 1)` |
| `has_estimated_amounts` | alguna noche del día con `is_estimated = 1` |
| `reservations_created` | reservas con `CAST(booked_at_source AS DATE)` = día. Se interpreta como fecha local de la fuente, sin conversión |
| `reservations_cancelled` | entradas de historial `to_status_code = 'cancelled'` con `COALESCE(source_changed_at, recorded_at_utc → hora local)` = día |
| `completed_stays`, `completed_stay_nights` | reservas con efectivo `completed` y `check_out` = día |
| `lead_time_days_sum`, `lead_time_reservations` | de las reservas creadas ese día: `DATEDIFF(DAY, booked, check_in)`, solo si es ≥ 0 |
| `report_currency` | `ops.property.currency`. **Decisión del usuario** |
| `fx_rate_type_code` | `'official'` si alguna noche del día fue convertida; si no, `NULL` |

- **Por canal** (`kpi_channel_daily`): mismo día y propiedad, agrupado por `reservation.source_system_code`. Guarda `reservations_count` (creadas ese día), `nights_sold` (noches), `lodging_revenue`, `commission_amount` y `has_estimated_amounts`. Solo se escriben filas de canales con actividad ese día. La suma por canal coincide con la propiedad por construcción, porque ambas salen de las mismas noches.
- **Mensuales:** `DELETE` de los meses tocados por el rango y luego `INSERT … SELECT SUM(...) GROUP BY mes` sobre las filas diarias, que ya están recalculadas.
- **Alternativa descartada:** guardar ratios (ocupación, ADR). La tabla ya guarda numeradores y denominadores, y Power BI calcula `ocupación = SUM(occupied) / SUM(available)` y `ADR = SUM(lodging) / SUM(occupied)` sin promediar promedios.

### D8. Cotizaciones

- Par: moneda de la reserva → moneda de la propiedad, tipo `official`. Se busca la tasa directa (`from = reserva, to = propiedad`) o la inversa (`1 / rate`), tomando la de mayor `effective_date <= stay_date` con `quality_status <> 'suspect'`.
- Se resuelve **por noche**, al regenerar noches, y se guarda en `report_currency`, `fx_rate_type_code`, `fx_rate_used` y `fx_rate_date`. Los KPIs solo multiplican.
- En la validación basta con que exista alguna tasa aplicable para el check-in. Una noche posterior siempre encuentra al menos esa.
- Moneda igual a la de la propiedad: no se completan las columnas de cotización (`ck_reservation_night_fx` lo permite).

### D9. Tabla `ops.unit_source_ref`

```
unit_source_ref_id INT IDENTITY PK
tenant_id, property_id, unit_id  → FK compuesta a ops.unit
source_system_code               → FK a ops.source_system
source_unit_ref NVARCHAR(200)
UNIQUE (tenant_id, source_system_code, source_unit_ref)
```
- RLS completo en `policy_ops`. `app_portal` la escribe (la configuración de unidades es del portal) y `app_job` la lee.
- La referencia se guarda tal como viene de la fuente. La comparación es sin mayúsculas por la intercalación de la base.

### D10. Permisos

- `DENY EXECUTE` a `app_portal` y `powerbi_reader` sobre `usp_upload_validate`, `usp_upload_import`, `usp_kpi_refresh`, `usp_reservation_rebuild_nights` y `usp_unit_availability_rebuild`. Sin este `DENY`, el `GRANT EXECUTE ON SCHEMA::analytics` del portal más el encadenamiento de propiedad (dueño `dbo`) le permitiría escribir en `analytics` a través del procedimiento.
- `app_job` ya tiene lo necesario. Hace falta verificar que tenga `INSERT/UPDATE` en `analytics.guest_profile` (lo cubre el `GRANT` de esquema) y `DELETE` en `ops.upload_row_error` para revalidar. Hoy solo tiene `INSERT`: se agrega `DELETE` acotado a esa tabla.
- `REFERENCES`/`EXECUTE` sobre el tipo `analytics.id_list` a `app_job`.

### D11. Datos sintéticos (`Seed.DevData.sql`)

- Se conservan los tenants, usuarios, propiedades, unidades y mapeos actuales. Se agregan `unit_source_ref` con nombres de anuncio realistas para algunas unidades, para ejercitar la correspondencia.
- Reservas generadas de forma **determinística**, sin `NEWID()` ni `RAND()` sin semilla, para que dos deploys den lo mismo. Se usa aritmética modular sobre un contador: por unidad, estadías de 2 a 6 noches con huecos de 0 a 4 días, desde hoy −365 hasta hoy +90. La tarifa varía por temporada (alta en enero, febrero y julio para Bariloche) y por canal.
- Mezcla de estados por posición: aproximadamente 8 % canceladas y 3 % no-show; el resto, según las fechas, queda confirmada, in-house o completada por la derivación. Tenant A con precio por noche (`nightly_rate_provided = 1`); Tenant B solo con totales (estimadas). Una reserva del Tenant A en USD, para ejercitar la conversión, con dos cotizaciones sintéticas USD→ARS.
- Cada tenant tiene una carga con todas sus reservas, más 2 filas inválidas a propósito (una con fechas invertidas y una con unidad desconocida). Las dos cargas terminan `completed_with_warnings`.
- Flujo: insertar `upload_batch` en `validating` → insertar staging → `sp_set_session_context` del tenant (no read-only) → `usp_upload_validate` → `usp_upload_import` → limpiar contexto. Después se llama a `usp_kpi_refresh` para todo el calendario, porque la importación solo recalcula el rango tocado.
- Se reescribe el chequeo de idempotencia del seed: si el Tenant A existe, no hace nada (igual que hoy).

## Risks / Trade-offs

- [Regenerar noches y disponibilidad completas en cada carga es más costoso que calcular diferencias] → Con volúmenes de piloto son milisegundos. Si molesta, se acota a las reservas cuyo hash cambió, que ya es el comportamiento.
- [`booked_at_source` se toma como fecha local sin zona horaria] → Las exportaciones de canal traen fecha sin hora o en hora local. Si una fuente trae UTC, su lector lo convierte antes de staging.
- [Una carga grande dentro de una sola transacción bloquea las tablas del tenant mientras dura] → Aceptable con volúmenes de piloto y el job procesando de a un tenant. RLS + filtro por tenant evitan que afecte a otros.
- [`reservations_cancelled` usa la fecha en que *registramos* la cancelación cuando la fuente no da la fecha real] → Una cancelación vieja importada por primera vez cae en el día de la carga. Se documenta en la explicación del KPI. Si la fuente trae la fecha, el lector la pone en `source_changed_at`. Requiere extender staging (Open Questions).
- [El seed generado no se parece a un negocio real] → Es solo para construir el tablero y probar. Las tarifas por temporada y la mezcla de estados dan curvas con forma creíble.
- [Express no tiene SQL Agent para el recálculo nocturno] → En dev se ejecuta a mano. En prod lo hace un Container Apps Job.

## Migration Plan

1. Publicar el dacpac nuevo. Los objetos nuevos son aditivos. `Seed.DevData.sql` no vuelve a correr sobre una base que ya tiene el Tenant A.
2. **Dev:** para ver los datos nuevos, borrar la base `FLSolutions` y volver a publicar (como indica `CLAUDE.md`).
3. **Prod:** no hay datos todavía. El seed de catálogos agrega los dos códigos de error nuevos.
4. Rollback: publicar el dacpac anterior. Los procedimientos y la tabla nueva se eliminan (`DropObjectsNotInSource` está en su valor por defecto, que en DacFx no borra; habría que borrarlos a mano). No hay pérdida de datos de clientes.

## Open Questions

- **Ingresos por penalidades de no-show y cancelación:** no se sabe si Airbnb o Booking informan el monto efectivamente cobrado. Cuando haya un archivo real se agregará una columna de KPI aparte, que no afecta ADR ni RevPAR. Hasta entonces el monto informado queda en `reservation.total_amount`.
- **Fecha real de cancelación:** si algún export la trae, se agrega `cancelled_at_source` a staging y el procedimiento la usa como `source_changed_at`.
- **Bloqueos desde archivo:** el formato de origen está por definir (PMS en el mes 5).
