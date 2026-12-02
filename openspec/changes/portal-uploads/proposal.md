# Proposal

## Why

Hoy las reservas solo entran a la base por SQL: el proceso de importación (`usp_upload_validate` / `usp_upload_import`) existe, pero nadie le entrega archivos y nadie lo ejecuta. Sin esto no hay prototipo: un piloto tiene que poder subir su archivo, ver qué pasó y encontrar sus indicadores actualizados. Es el tercero de los cuatro cambios del portal y usa las unidades y anuncios que dejó `portal-config`.

## What Changes

- **Subir un archivo** (`/Cargas`): `.csv` o `.xlsx` de hasta 10 MB (`.xls` se rechaza con un mensaje que dice qué hacer). El archivo se guarda en una carpeta local detrás de `IFileStore` (Blob Storage después), en `{tenant_id}/{upload_id}/…`, con su huella SHA-256.
- **Reconocer el formato solo:** si los encabezados coinciden con la plantilla de FL o con un mapeo activo del cliente, la carga pasa directo a confirmar. Si no, queda en "requiere mapeo".
- **Mapeo** (solo administradores): columnas, formato de fecha, separador decimal, moneda por defecto, canal y traducción de estados y canales, con sugerencias por nombre parecido (sin IA) y vista previa de 10 filas. Las columnas con datos personales se marcan "no se importa" y no se pueden asignar. **Sin columna de N° de reserva no se puede guardar el mapeo y la carga no avanza.** Guardar crea un mapeo nuevo o una versión nueva (las versiones son inmutables).
- **Un member** sube archivos con formatos ya mapeados. Si el formato es nuevo, la carga queda esperando a que un administrador arme el mapeo (decidido con el usuario).
- **Confirmar:** vista previa de 10 filas, cantidad de filas, mapeo usado y aviso si el archivo es idéntico a uno ya completado. Confirmar deja la carga en "validando". Cancelar solo se puede antes de eso y no se deshace.
- **Proceso en segundo plano:** toma las cargas confirmadas, lee el archivo, llena `staging.reservation` y los errores de lectura, y ejecuta validación e importación **de corrido** (decidido con el usuario: no vuelve a pedir confirmación). También atiende los pedidos de `ops.recalc_request` que hoy quedan sin atender y hace una pasada diaria por cliente (estados por fecha, calendario y KPIs). En dev corre dentro del portal; en prod será un Container Apps Job con el mismo código.
- **Lista y detalle de cargas:** estado agrupado (procesando, necesita tu revisión, completada, con errores, cancelada), totales, errores por fila con mensaje y acción sugerida, y aviso de cuándo se ven los datos nuevos. La página se actualiza sola mientras la carga se procesa.
- **Plantilla de FL descargable** (`.xlsx` con hoja de instrucciones).
- **Mapeos:** lista de los mapeos del cliente; se desactivan, nunca se borran.

## Capabilities

### New Capabilities
- `portal-uploads`: subir archivos, reconocer el formato, mapear, confirmar, cancelar y seguir las cargas desde el portal.
- `background-processing`: el proceso que ejecuta el trabajo pendiente de cada cliente (cargas confirmadas, pedidos de recálculo y pasada diaria) con la identidad del job y de a un cliente por vez.

### Modified Capabilities
(ninguna: las reglas de validación e importación siguen siendo las de `import-processing`; lo nuevo de la base, como conservar los errores de lectura, queda en `background-processing`)

## Impact

- **Base:** ya están (WIP verificado el 01/12): `usp_upload_validate` conserva los errores de lectura, `ops.usp_list_pending_work`, `analytics.usp_recalc_request_process`. Nuevo: `analytics.usp_tenant_daily_refresh` para la pasada diaria; `DENY EXECUTE` al portal y a Power BI sobre `usp_reservation_refresh_effective_status`, que hoy el portal podría ejecutar. Tests tSQLt en `test_background_work`.
- **Código:** `FLSolutions.Core/Imports` (servicio de cargas y mapeos, escritura a staging), `FLSolutions.Core/Files` (`IFileStore` + carpeta local), `FLSolutions.Core/Background` (el proceso), `IPowerBiRefresher` vacío en dev. Páginas `/Cargas/*` y `/Configuracion/Mapeos`. Servicio en segundo plano registrado en el portal cuando la configuración lo habilita.
- **Fuera de alcance:** lectores propios de Airbnb y Booking (hace falta un archivo real), mapeo con IA (mes 4), Blob Storage, actualización real del dataset de Power BI, mails de aviso, borrar archivos viejos (ciclo de vida) y la pantalla de administración interna (`portal-admin`).
