# Tasks

## 1. Base: catálogo, tabla de correspondencia, tipo y permisos

- [x] 1.1 Agregar `missing_fx_rate` (fila) y `processing_error` (carga) a `ops.upload_error_code` en `Seed.Catalogs.sql`; verificar con un publish en dev que existen y que `DeployReport` queda vacío en un segundo publish
- [x] 1.2 Crear `ops.unit_source_ref` (D9) con su FK compuesta, `UNIQUE (tenant_id, source_system_code, source_unit_ref)` y predicados FILTER/BLOCK en `policy_ops`; verificar que `test_schema_rules` (RLS en toda tabla con `tenant_id`) sigue en verde
- [x] 1.3 Crear el tipo tabla `analytics.id_list` y los permisos de D10 (`DENY EXECUTE` al portal y Power BI sobre los procedimientos de proceso, `DELETE` en `upload_row_error` y `EXECUTE` sobre el tipo para `app_job`); verificar con `dotnet build` sin errores
- [x] 1.4 Agregar a `test_util` un helper que cree una carga en `validating` con filas de staging a partir de una tabla de parámetros, y uno que fije el contexto del tenant; verificar que lo usa un test trivial que pasa

## 2. Validación de cargas

- [x] 2.1 Implementar `analytics.usp_upload_validate` (D1, D2, D3): chequeo de contexto y estado, limpieza de errores previos, chequeos 1 a 8, totales y transición a `ready_to_import` o `failed`; verificar con `dotnet build`
- [x] 2.2 Crear la clase `test_upload_validation` con un test por escenario de la spec `import-processing` (estado incorrecto, sin tenant, carga de otro tenant, fechas invertidas, sin ID de origen, estado desconocido, anuncio registrado, anuncio desconocido, correspondencia de otro tenant, filas repetidas, todas inválidas, mensajes sin datos de la fila, revalidación idempotente); verificar con `Run-Tests.ps1 -TestClass test_upload_validation` en verde
- [x] 2.3 Agregar a `test_tenant_isolation` el test "el portal no puede ejecutar la validación ni la importación ni el cálculo de KPIs" vía `test_util.run_as`; verificar en verde

## 3. Noches y disponibilidad

- [x] 3.1 Implementar `analytics.usp_reservation_rebuild_nights` (D5, D8): borrar y regenerar noches, montos por noche o reparto uniforme exacto al centavo, alojamiento derivado de total menos impuestos, sin noches para canceladas y no-show, y conversión por noche; verificar con `dotnet build`
- [x] 3.2 Implementar `analytics.usp_unit_availability_rebuild` (D6): calendario por unidad, borrar las derivadas del rango, `occupied` con reserva, `available` en el resto, preservando `file` y `manual`; verificar con `dotnet build`
- [x] 3.3 Crear la clase `test_nights_availability`: reparto 33,33/33,33/33,34, montos por noche sin marca de estimación, cancelada sin noches, conversión USD→ARS con tasa directa e inversa, ocupada/disponible, bloqueo manual preservado y calendario hasta 12 meses después de hoy; verificar en verde

## 4. Importación

- [x] 4.1 Implementar `analytics.usp_upload_import` (D1, D2, D4): `processing` en su propia transacción, upsert por ID de origen con salto por `row_hash` igual, procedencia, estado de la fuente con origen `file` e historial, perfil de huésped, reasignación de unidad, llamada a noches, disponibilidad y estados, totales, cierre, y `CATCH` que deja `failed` con `processing_error`; verificar con `dotnet build`
- [x] 4.2 Crear la clase `test_upload_import` con los escenarios de la spec: no importa sin validar, carga parcial que no borra, mismo archivo dos veces sin cambios, archivo que corrige un estado derivado, confirmada con fechas pasadas termina completada con historial `file` + `system`, perfil sin otros datos, reserva que se cancela queda sin noches, carga con una fila rechazada da `completed_with_warnings` 10/9/1, y fallo simulado que revierte todo y deja `failed`; verificar en verde

## 5. KPIs

- [x] 5.1 Implementar `analytics.usp_kpi_refresh` (D7): diarios por propiedad y canal en el rango, mensuales de los meses tocados como suma de diarios, `calc_version = '1'`; conectarlo al final de `usp_upload_import` con el rango afectado; verificar con `dotnet build`
- [x] 5.2 Crear la clase `test_kpi_calculation` con los escenarios de la spec `kpi-calculation` (recálculo repetido, mes completo desde un rango parcial, día sin reservas, fuera de servicio, bloqueo del propietario con política por defecto, mantenimiento en el denominador, noche estimada, noche en otra moneda, anticipación, reserva sin fecha de reserva, suma por canal igual a la propiedad, versión de cálculo, KPIs actualizados tras una carga); verificar en verde
- [x] 5.3 Documentar en `CLAUDE.md` (sección del modelo de datos) las reglas de KPIs y de reparto que quedaron decididas (reparto uniforme, no-show sin noches ni ingreso, mantenimiento en el denominador, moneda de la propiedad, cotización oficial por fecha de estadía) y el contrato de procedimientos para la API; verificar que el texto coincide con D5 a D8

## 6. Datos sintéticos para el tablero

- [x] 6.1 Reescribir `Seed.DevData.sql` según D11 (generación determinística de 15 meses por unidad, correspondencias de anuncios, una reserva en USD con cotizaciones, 2 filas inválidas por tenant, flujo validar → importar con contexto de tenant y recálculo completo de KPIs); verificar borrando la base de dev y publicando, sin errores
- [x] 6.2 Verificar el escenario "Datos listos para el tablero": consultar `bi.kpi_daily` y `bi.kpi_monthly` como `db_owner` y confirmar meses desde hoy −12 hasta hoy +3 para cada tenant y una carga `completed_with_warnings` por tenant; agregar ese chequeo como test en `test_schema_rules` o en una clase `test_dev_seed` que se saltee si no existen los tenants sintéticos
- [x] 6.3 Ajustar los tests existentes que dependían de la forma del seed anterior, si alguno falla; verificar `Run-Tests.ps1` completo en verde

## 7. Verificación integral

- [x] 7.1 Publicar dos veces seguidas en dev y verificar que el segundo `DeployReport` sale vacío
- [x] 7.2 Correr la suite completa de tSQLt y verificar exit code 0 con todas las clases (existentes y nuevas) en verde
- [ ] 7.3 Conectar Power BI Desktop a `.\SQLEXPRESS` / `FLSolutions` (esquema `bi`) y verificar que `bi.kpi_daily`, `bi.kpi_monthly` y `bi.kpi_channel_monthly` cargan filas para los dos tenants

## Workflow follow-up

- Revisar los artefactos y, cuando estén aprobados, implementar con `/opsx:apply`.
- Archivar el change con `/opsx:archive` cuando la verificación integral esté completa.
