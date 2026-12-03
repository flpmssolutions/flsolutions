# Design

## Context

- Ver `proposal.md` (Why). Los requisitos están en `specs/portal-uploads` y `specs/background-processing`.
- Ya existen y están probados: el proceso `usp_upload_validate` → `usp_upload_import` (exige la carga en `validating` y `ready_to_import`, tenant en `SESSION_CONTEXT`, solo `app_job`), la lectura de archivos y el mapeo en .NET (`FLSolutions.Core/Imports`: `TabularReader`, `MappingSuggester`, `MappingValidator`, `RowConverter`, `FlTemplate`, con 69 tests unitarios) y, del WIP verificado el 01/12, `ops.usp_list_pending_work`, `analytics.usp_recalc_request_process` y la conservación de errores de lectura en `usp_upload_validate`.
- Permisos actuales: `app_portal` tiene `SELECT/INSERT/UPDATE` sobre `ops` y `staging`, sin `DELETE`. `app_job` tiene `SELECT` sobre `ops` más `UPDATE` de `upload_batch`/`recalc_request` e `INSERT/DELETE` de `upload_row_error`, y todo sobre `staging` y `analytics`. El trigger `tr_upload_batch_status_history` registra cada cambio de estado con el `user_id` de la sesión o "system".
- `ops.mapping_version` es inmutable (trigger) y su `column_map` es JSON (`MappingDefinition`, que ya incluye `HeaderSignature`).

## Goals / Non-Goals

**Goals:**
- Que el flujo completo (subir → reconocer o mapear → confirmar → procesar → ver el resultado) funcione en la PC de dev sin Azure, con el mismo código que después corra en prod.
- Que el portal nunca ejecute procesos pesados dentro de un pedido web, y que el proceso en segundo plano nunca vea más de un cliente por sesión.

**Non-Goals:**
- Escalar a varias réplicas del portal con el proceso adentro (en prod el proceso es un Container Apps Job aparte).
- Reintentos automáticos de cargas fallidas: el cliente vuelve a subir el archivo.

## Decisions

### D1. Quién mueve cada estado de la carga
| Estado | Lo pone | Cuándo |
|---|---|---|
| `received` | portal | al guardar el archivo (alta de `upload_batch`) |
| `requires_mapping` / `requires_confirmation` | portal | en el mismo pedido, según D4 |
| `failed` + `invalid_file` | portal | el archivo tiene extensión válida pero no se puede leer |
| `cancelled` | portal | `UPDATE ... WHERE status_code IN ('requires_mapping','requires_confirmation')` |
| `validating` | portal | al confirmar (mismo `UPDATE` condicionado a `requires_confirmation`) |
| `ready_to_import` → `processing` → resultado | job | procedimientos existentes |
| `failed` + `invalid_file` / `processing_error` | job | archivo inexistente o error inesperado (D7) |

`pending` y `analyzing` no se usan: el análisis ocurre dentro del pedido que sube el archivo y no tiene sentido mostrarlo. Los `UPDATE` del portal condicionados al estado de origen evitan carreras con el job (que solo toma `validating`) y con un doble clic.
- *Alternativa descartada:* procedimientos `EXECUTE AS OWNER` para cada transición. No aportan control: el portal ya tiene `UPDATE` sobre `ops` y la regla queda en `UploadService`, igual que las de `portal-config`.

### D2. `IFileStore` con versión local
`IFileStore` (`SaveAsync(path, stream)`, `OpenReadAsync(path)`, `ExistsAsync(path)`). La versión de dev (`LocalFileStore`) guarda bajo `Files:Root` (por defecto `%LOCALAPPDATA%/FLSolutions/uploads`, fuera del repositorio y de `bin/`, así un build limpio no borra los archivos). La ruta es `{tenant_id}/{upload_id}/{nombre-saneado}.{ext}`: se inserta la carga y se completa `blob_path` en la misma transacción, una vez conocido el `upload_id`. Las rutas se arman solo en el servidor y se rechaza cualquier `..` o separador en el nombre. Blob Storage implementa la misma interfaz más adelante.

### D3. El portal lee el archivo para analizarlo; el job llena staging
El portal lee el archivo completo (≤ 10 MB, ≤ 50.000 filas) al subirlo y al mostrar el mapeo o la confirmación: necesita encabezados, valores distintos de estado y canal, y 10 filas de vista previa. No escribe en `staging`.

El job, al tomar una carga en `validating`, vuelve a leer el archivo de `IFileStore`, lo convierte con la versión de mapeo de la carga (`RowConverter`) y en **una transacción** borra lo que hubiera de un intento anterior (filas de staging y errores de lectura de esa carga), inserta las filas y los errores de lectura (`invalid_date`, `invalid_amount`) y actualiza `rows_read`. Las filas van por lotes de `INSERT` parametrizados.
- *Alternativa descartada:* que el portal llene staging al confirmar. Convertir e insertar 50.000 filas dentro de un pedido web es lento, y staging no se puede limpiar desde el portal (no tiene `DELETE`) si el intento queda a medias.
- *Alternativa descartada:* `SqlBulkCopy`. No está claro que respete los predicados de bloqueo del RLS bajo `EXECUTE AS USER`, y no hace falta para estos volúmenes.

### D4. Reconocimiento del formato por huella de encabezados
`TextNormalizer.HeaderSignature` (encabezados normalizados, sin importar el orden ni las tildes) se guarda dentro del JSON de cada versión. Al subir un archivo, `UploadService` busca, en este orden: la plantilla de FL (`FlTemplate.Matches`) y después la última versión de cada mapeo **activo** del cliente con la misma huella (a lo sumo unas decenas de filas, se compara en .NET). La plantilla de FL se materializa como un mapeo del cliente la primera vez que se usa (nombre `Plantilla FL`, canal `spreadsheet`), porque `upload_batch.mapping_version_id` apunta a una versión del cliente.
- *Alternativa descartada:* una columna `header_signature` en `ops.mapping_version`. Obliga a cambiar una tabla con RLS y no hace falta buscar por índice.

### D5. Mapeos: versiones y permisos
`MappingService.SaveAsync` valida con `MappingValidator` (que ya rechaza la falta de N° de reserva, las columnas inexistentes o con datos personales y los valores fuera de catálogo) y crea `import_mapping` + versión 1, o una versión `max + 1` del mapeo elegido, con `source_id_column`, `approved_by_user_account_id` y `approved_at_utc`. En la misma transacción asigna la versión a la carga y la pasa a `requires_confirmation`. El canal del mapeo (`import_mapping.source_system_code`) es el `DefaultSourceSystem`. La página de mapeo exige `TenantAdmin`. La política se aplica a cada página (no a toda la carpeta `/Cargas`, porque los members suben y confirman). Desactivar o activar es un `UPDATE` de `is_active` y queda en `audit_event`.

### D6. Errores de lectura conservados (ya implementado)
`usp_upload_validate` no borra `invalid_date` ni `invalid_amount` al reiniciar, los copia a `#err` para que la fila quede inválida, no agrega `missing_required_value` sobre la misma celda y no inserta errores ya guardados. Los nombres de columna son los del dato canónico (`check_in`, `lodging_amount`…), iguales en .NET y en SQL. Cubierto por `test_background_work`.

### D7. Proceso en segundo plano
`BackgroundWorkRunner` (en `FLSolutions.Core/Background`) hace una pasada:
1. `ops.usp_list_pending_work` con `DbRole.Job` sin tenant (`EXECUTE AS OWNER`, devuelve solo `tenant_id`).
2. Por cada tenant, una sesión `OpenJobAsync(tenant)` y `sp_getapplock` exclusivo por tenant (de sesión, con espera 0: si otro proceso lo tiene, se saltea ese tenant en esta pasada).
3. Cargas del tenant en `validating` y `ready_to_import`, por antigüedad. Una en `validating` pasa por D3, `usp_upload_validate` y, si quedó `ready_to_import`, `usp_upload_import`. Una ya en `ready_to_import` (corte entre los dos pasos) se importa.
4. Pedidos de recálculo pendientes del tenant, por antigüedad: `analytics.usp_recalc_request_process`.

Cada carga y cada pedido van en su propio `try`: un error inesperado se registra en el log con el `upload_id`, deja la carga en `failed` con `processing_error` (si el procedimiento no lo hizo ya) y el runner sigue. El mensaje que ve el cliente es siempre el del catálogo.

En dev lo ejecuta `BackgroundWorkService` (`BackgroundService` del portal) cada `BackgroundWork:PollSeconds` (5 s), solo si `BackgroundWork:Enabled` es `true` (así en `appsettings.Development.json`, apagado por defecto). En prod el portal lo deja apagado y un Container Apps Job llama al mismo runner. Los tests de integración llaman a `RunOnceAsync()` directamente, con el servicio apagado.
- *Alternativa descartada:* un proyecto de consola aparte ya en este cambio. Suma una pieza para levantar a mano en dev, y el runner ya queda listo para envolverlo cuando llegue Azure.

### D8. Pasada diaria: `analytics.usp_tenant_daily_refresh`
Procedimiento nuevo (solo `app_job`, tenant de `SESSION_CONTEXT`, `@as_of_utc` para tests): `usp_reservation_refresh_effective_status`, después `usp_unit_availability_rebuild` para las unidades activas de propiedades activas (extiende el calendario a 12 meses después de hoy) y `usp_kpi_refresh` sobre el rango con calendario o KPIs del tenant. Mismo patrón de transacción que `usp_recalc_request_process`. El runner la ejecuta para cada tenant de `ops.usp_list_active_tenants` la primera vez que corre en el día (fecha UTC) a partir de `BackgroundWork:DailyRunUtcHour` (6, las 3 de Argentina). Recuerda en memoria el último día corrido: reiniciar el portal puede repetirla, y es idempotente.
- *Alternativa descartada:* insertar un pedido de recálculo "nightly" por tenant. `app_job` no tiene `INSERT` sobre `ops.recalc_request` y mezcla pedidos de usuarios con la rutina.

### D9. Actualización del tablero
`IPowerBiRefresher.RequestRefreshAsync(tenantId)`. La versión de dev solo escribe en el log. El runner la llama una vez por tenant al final de la pasada si alguna carga terminó en `completed` o `completed_with_warnings` con filas aceptadas. El límite de 8 actualizaciones por día de Pro queda para la implementación real.

### D10. Páginas
- `/Cargas` (lista + formulario de subida + enlace a la plantilla), `/Cargas/Detalle/{id}`, `/Cargas/Mapeo/{id}` (`TenantAdmin`), `/Cargas/Confirmar/{id}`, `/Cargas/Plantilla` (descarga) y `/Configuracion/Mapeos`. Todas heredan de `PortalPage` (pedido, `Flash`, redirección). Una carga de otro cliente no la devuelve la consulta (RLS) y la página responde 404.
- El detalle se refresca con `<meta http-equiv="refresh" content="5">` solo mientras el estado esté en el grupo "procesando". Así no hace falta JavaScript.
- La vista previa del mapeo se recalcula con un `POST` del formulario ("Ver vista previa") que no guarda nada. Guardar es otro botón.
- El límite de 10 MB se aplica en el servidor (`RequestSizeLimit` en la página de subida y `TabularReader.MaxFileBytes`).
- El menú suma "Cargas" para todos los roles y "Mapeos" dentro de Configuración para administradores.

### D11. Permisos que faltaban
`DENY EXECUTE` a `app_portal` y `powerbi_reader` sobre `analytics.usp_reservation_refresh_effective_status` (hoy el portal lo puede ejecutar por el `GRANT EXECUTE` del esquema) y sobre el nuevo `usp_tenant_daily_refresh`. Test tSQLt de permisos en `test_background_work`.

## Risks / Trade-offs

- [El proceso corre dentro del portal en dev] → Con más de una instancia del portal habría dos procesos. Mitigación: el `sp_getapplock` por tenant y los `UPDATE` condicionados al estado evitan el doble procesamiento. En prod el portal lo deja apagado.
- [La carga queda en `validating` si el portal se cae a mitad de una pasada] → La siguiente pasada la retoma: D3 limpia el intento anterior y los procedimientos son repetibles.
- [Archivo de 50.000 filas leído entero en memoria en cada vista de mapeo] → Aceptable con el tope de 10 MB. Si molesta, se cachea el análisis por `upload_id`.
- [Archivos guardados en disco local en dev] → Contienen datos personales de huéspedes si alguien sube un archivo real. La regla vigente es solo datos sintéticos en dev, con BitLocker. La carpeta está fuera del repo.
- [La pasada diaria se repite al reiniciar] → Es idempotente. Solo cuesta tiempo de cálculo.

## Migration Plan

Publicar el `.sqlproj` (procedimiento nuevo y `DENY`). No hay cambios de tablas, así que no se recrea ninguna security policy. Después, desplegar el portal con `BackgroundWork:Enabled` según el ambiente. Rollback: volver a la versión anterior del portal. Las cargas que hayan quedado en `requires_*` no molestan.
