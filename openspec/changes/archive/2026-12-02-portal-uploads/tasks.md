# Tasks

## 1. Base de datos

- [x] 1.1 `usp_upload_validate` conserva los errores de lectura `invalid_date` / `invalid_amount` (D6); verificado con `test_background_work` (WIP `b275118`, probado el 01/12)
- [x] 1.2 `ops.usp_list_pending_work` y `analytics.usp_recalc_request_process` con sus permisos (D7); verificado con `test_background_work`
- [x] 1.3 Procedimiento `analytics.usp_tenant_daily_refresh` (D8): tests tSQLt en `test_background_work` (una reserva con check-in hoy queda In-House con historial "system", el calendario llega a 12 meses después de hoy, una segunda pasada no cambia nada, sin tenant falla)
- [x] 1.4 `DENY EXECUTE` a `app_portal` y `powerbi_reader` sobre `usp_reservation_refresh_effective_status` y `usp_tenant_daily_refresh` (D11); test de permisos en `test_background_work`
- [x] 1.5 Publicar en `FLSolutions_Test`, `Run-Tests.ps1 -Database FLSolutions_Test` en verde y `DeployReport` sin cambios pendientes

## 2. Archivos y servicios de cargas (Core)

- [x] 2.1 `IFileStore` + `LocalFileStore` (`Files:Root`, rutas `{tenant}/{upload}/…` armadas en el servidor, rechazo de `..` y separadores) (D2); tests unitarios de rutas y de lectura/escritura en una carpeta temporal
- [x] 2.2 `UploadService.CreateAsync`: tamaño y extensión, lectura, huella SHA-256, alta en `received` y paso a `requires_mapping` / `requires_confirmation` / `failed` + `invalid_file` (D1, D4), incluida la materialización del mapeo `Plantilla FL`; tests de integración (plantilla reconocida, formato mapeado reconocido, formato nuevo, archivo ilegible, aislamiento entre clientes)
- [x] 2.3 `UploadService`: consulta de lista y detalle (totales, errores por fila, grupo de UI), aviso de archivo idéntico a uno completado del mismo cliente, confirmar y cancelar con `UPDATE` condicionado al estado (D1); tests de integración (cancelar en estado no permitido, archivo idéntico solo dentro del cliente, confirmar deja historial con el usuario)
- [x] 2.4 `MappingService`: sugerencia + vista previa de 10 filas, guardar mapeo nuevo o versión nueva con aprobador y pasar la carga a `requires_confirmation`, listar y activar/desactivar con `audit_event` (D5); tests de integración (sin N° de reserva no guarda, columna personal rechazada, versión nueva no toca cargas anteriores, desactivado deja de reconocerse, member rechazado)

## 3. Proceso en segundo plano

- [x] 3.1 Escritura a staging desde el archivo (D3): borrar el intento anterior, insertar filas y errores de lectura por lotes y `rows_read`, en una transacción con `DbRole.Job`; test de integración (reintento sin duplicados, fecha ilegible llega como error de lectura)
- [x] 3.2 `BackgroundWorkRunner.RunOnceAsync` (D7): tenants pendientes, `sp_getapplock` por tenant, cargas `validating` / `ready_to_import`, pedidos de recálculo, aislamiento de fallos con `processing_error` y archivo inexistente con `invalid_file`; tests de integración (carga de punta a punta termina completada con reservas en `analytics`, carga con filas rechazadas termina con observaciones, un fallo en el Tenant A no frena al Tenant B, desactivar una unidad desde el portal se refleja en `bi.kpi_daily`)
- [x] 3.3 Pasada diaria en el runner (`usp_list_active_tenants` + `usp_tenant_daily_refresh`, una vez por día UTC desde `DailyRunUtcHour`) (D8); test unitario de la decisión de "ya corrió hoy"
- [x] 3.4 `IPowerBiRefresher` con versión de dev que solo escribe en el log, llamado una vez por tenant con cargas completadas (D9); test que verifica la llamada
- [x] 3.5 `BackgroundWorkService` (`BackgroundService`) con `BackgroundWork:Enabled` / `PollSeconds`, encendido en `appsettings.Development.json` y apagado en los tests (`PortalApp`); verificar con `dotnet run` que una carga confirmada se procesa sola

## 4. Pantallas

- [x] 4.1 `/Cargas`: formulario de subida (límite de 10 MB en el servidor), lista con estado agrupado y enlace a `/Cargas/Plantilla`; el menú suma "Cargas" (D10)
- [x] 4.2 `/Cargas/Mapeo/{id}` (`TenantAdmin`): columnas con sugerencia, columnas personales "no se importa", formato de fecha, separador, moneda, canal, traducción de estados y canales, "Ver vista previa" y "Guardar"; un member ve el aviso de que un administrador tiene que definir el formato
- [x] 4.3 `/Cargas/Confirmar/{id}`: vista previa, cantidad de filas, mapeo usado, aviso de archivo idéntico, Confirmar y Cancelar
- [x] 4.4 `/Cargas/Detalle/{id}`: totales, errores por fila con acción sugerida (unidad desconocida enlaza a los anuncios de la propiedad), refresco automático mientras procesa y aviso de cuándo se ven los datos en el tablero
- [x] 4.5 `/Configuracion/Mapeos`: lista, activar y desactivar
- [x] 4.6 Tests de páginas: carga ajena 404 en detalle, mapeo, confirmar y cancelar; member rechazado en el mapeo; cliente suspendido no puede subir, confirmar ni cancelar pero ve la lista; `.xls` rechazado
- [x] 4.7 Revisión visual en 1280 px y en 390 px de las cinco pantallas

## 5. Integración y documentación

- [x] 5.1 Prueba manual de punta a punta en dev: descargar la plantilla, completarla, subirla como Ana, confirmar, ver la carga completada y los números nuevos en el inicio; subir un formato nuevo como Carla (member) y completarlo como Ana
- [x] 5.2 `CLAUDE.md` (decisiones vigentes del portal: cargas, proceso en segundo plano, `Files:Root`, `BackgroundWork:*`) y entrada en `NOVEDADES.md`
- [x] 5.3 `dotnet build FLSolutions.sln`, tSQLt y `dotnet test` en verde

## Workflow follow-up

- Archivar el cambio con `/opsx:archive portal-uploads` cuando el usuario revise la prueba manual.
