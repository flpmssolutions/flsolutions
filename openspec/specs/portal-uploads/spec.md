# portal-uploads Specification

## Purpose

Define cómo un cliente sube sus archivos de reservas desde el portal, cómo se reconoce o se mapea el formato, cómo se confirma o cancela una carga y cómo se sigue su resultado.

## Requirements

### Requirement: Formatos y tamaño de archivo
El portal SHALL aceptar archivos `.csv` y `.xlsx` de hasta 10 MB. Cualquier otro formato, incluido `.xls`, y los archivos más grandes SHALL rechazarse al subirlos con un mensaje que diga qué hacer. Un archivo con extensión válida que no se puede leer SHALL quedar registrado como carga fallida con el código `invalid_file`.

#### Scenario: Archivo .xls
- **WHEN** Ana sube `reservas.xls`
- **THEN** la carga se rechaza con un mensaje que pide guardarlo como `.xlsx` o `.csv`, y no se crea ninguna carga

#### Scenario: Archivo de más de 10 MB
- **WHEN** Ana sube un `.csv` de 12 MB
- **THEN** la carga se rechaza con un mensaje que nombra el límite

#### Scenario: Archivo ilegible
- **WHEN** Ana sube un `.xlsx` dañado
- **THEN** queda una carga fallida con el código `invalid_file` y su mensaje del catálogo

### Requirement: Archivo guardado por cliente y carga
Cada archivo aceptado SHALL guardarse en una ubicación privada con la ruta `{tenant_id}/{upload_id}/…` y la carga SHALL registrar el nombre del archivo, la ruta, el tamaño, la huella SHA-256 y el usuario que la subió. El cliente se toma de la sesión, nunca del pedido.

#### Scenario: Carga registrada
- **WHEN** Ana sube un archivo
- **THEN** la carga queda en el Tenant A con su ruta bajo la carpeta del Tenant A, la huella del contenido y Ana como usuaria

### Requirement: Reconocimiento automático del formato
Al subir un archivo, el sistema SHALL buscar un mapeo activo del cliente o la plantilla de FL con los mismos encabezados. Si lo encuentra, la carga SHALL pasar a "requiere confirmación" con ese mapeo. Si no, SHALL quedar en "requiere mapeo".

#### Scenario: Plantilla de FL
- **WHEN** Ana sube un archivo con los encabezados de la plantilla de FL
- **THEN** la carga queda en "requiere confirmación" sin pasar por la pantalla de mapeo

#### Scenario: Formato ya mapeado
- **GIVEN** Ana ya aprobó un mapeo para un formato
- **WHEN** sube otro archivo con los mismos encabezados
- **THEN** la carga queda en "requiere confirmación" con la última versión de ese mapeo

#### Scenario: Formato nuevo
- **WHEN** Ana sube un archivo con encabezados que no coinciden con ningún mapeo activo
- **THEN** la carga queda en "requiere mapeo"

### Requirement: Mapeo solo para administradores
Solo un `admin` del cliente SHALL poder crear o modificar mapeos. Un `member` que sube un formato nuevo SHALL ver que la carga espera a que un administrador defina el formato. La carga SHALL quedar en "requiere mapeo" para que un administrador la complete.

#### Scenario: Member con formato nuevo
- **WHEN** un member sube un archivo con un formato sin mapeo
- **THEN** la carga queda en "requiere mapeo" y el member ve que un administrador tiene que definir el formato

#### Scenario: Member intenta guardar un mapeo
- **WHEN** un member envía el formulario de mapeo
- **THEN** no se crea ningún mapeo y la carga no cambia

#### Scenario: Administrador completa la carga del member
- **WHEN** Ana abre la carga del member y guarda un mapeo válido
- **THEN** la carga pasa a "requiere confirmación" con ese mapeo

### Requirement: Contenido del mapeo
El mapeo SHALL indicar qué columna del archivo corresponde a cada dato de la reserva, el formato de fecha, el separador decimal, la moneda por defecto, el canal del archivo y la traducción de estados y canales. La pantalla SHALL proponer una sugerencia por nombre de columna y una vista previa de 10 filas convertidas.

#### Scenario: Sugerencia y vista previa
- **WHEN** Ana abre el mapeo de un archivo con una columna "Check in"
- **THEN** la columna aparece sugerida como fecha de entrada y la vista previa muestra hasta 10 filas convertidas con ese mapeo

#### Scenario: Traducción de estados
- **WHEN** el archivo trae el estado "Anulada" y Ana lo traduce a Cancelada
- **THEN** las filas con "Anulada" llegan como `cancelled`

### Requirement: Mapeo sin N° de reserva rechazado
Un mapeo sin columna de número o código de reserva de origen SHALL no poder guardarse, con un mensaje claro, y la carga SHALL no avanzar a validación.

#### Scenario: Falta la columna de N° de reserva
- **WHEN** Ana guarda un mapeo sin asignar la columna de N° de reserva
- **THEN** el mapeo no se guarda, el mensaje explica que sin ese dato no se pueden evitar duplicados y la carga sigue en "requiere mapeo"

### Requirement: Columnas con datos personales
Las columnas cuyo nombre indica un dato personal del huésped (nombre, documento, email, teléfono, dirección) SHALL marcarse "no se importa" y SHALL no poder asignarse a ningún dato.

#### Scenario: Columna de email
- **WHEN** el archivo tiene una columna "Email del huésped"
- **THEN** aparece marcada "no se importa" y un mapeo que la asigna se rechaza

### Requirement: Versiones de mapeo inmutables
Guardar un mapeo SHALL crear un mapeo nuevo con su versión 1 o una versión nueva de un mapeo existente, con el administrador que la aprobó. Una versión guardada SHALL no modificarse, y cada carga SHALL registrar la versión de mapeo con la que se leyó.

#### Scenario: Corregir un mapeo
- **WHEN** Ana corrige un mapeo existente
- **THEN** se crea una versión nueva, las cargas anteriores siguen apuntando a la versión con la que se leyeron y los archivos nuevos usan la última

### Requirement: Mapeos se desactivan, no se borran
Un administrador SHALL poder ver los mapeos de su cliente y desactivarlos o volver a activarlos. Un mapeo desactivado SHALL dejar de reconocerse automáticamente. Ningún mapeo SHALL borrarse.

#### Scenario: Desactivar un mapeo
- **WHEN** Ana desactiva un mapeo y sube un archivo con esos encabezados
- **THEN** la carga queda en "requiere mapeo"

### Requirement: Confirmación antes de validar
Antes de procesar, la carga SHALL mostrar la cantidad de filas, el mapeo usado y una vista previa de 10 filas. Solo al confirmar SHALL pasar a "validando". Un member SHALL poder confirmar cargas con mapeos aprobados.

#### Scenario: Confirmar
- **WHEN** Ana confirma una carga en "requiere confirmación"
- **THEN** la carga pasa a "validando" y queda en el historial con Ana como autora

### Requirement: Archivo idéntico a uno ya completado
Si el archivo tiene la misma huella que una carga completada del mismo cliente, la confirmación SHALL avisarlo con la fecha de esa carga antes de dejar confirmar.

#### Scenario: Mismo archivo dos veces
- **GIVEN** Ana completó una carga con un archivo
- **WHEN** sube exactamente el mismo archivo
- **THEN** la pantalla de confirmación avisa que ese archivo ya se cargó y en qué fecha, y Ana puede confirmar o cancelar

#### Scenario: Mismo archivo en otro cliente
- **WHEN** Bruno sube un archivo idéntico a uno que completó Ana
- **THEN** Bruno no recibe ningún aviso

### Requirement: Cancelar antes de procesar
Quien subió la carga o un administrador SHALL poder cancelarla mientras esté en "requiere mapeo" o "requiere confirmación". Una carga cancelada SHALL no procesarse ni volver a activarse. En cualquier otro estado SHALL no poder cancelarse.

#### Scenario: Cancelar en confirmación
- **WHEN** Ana cancela una carga en "requiere confirmación"
- **THEN** la carga queda cancelada y el proceso en segundo plano nunca la toma

#### Scenario: Cancelar una carga completada
- **WHEN** Ana intenta cancelar una carga completada
- **THEN** la operación se rechaza y la carga no cambia

### Requirement: Lista y detalle de cargas
El portal SHALL listar las cargas del cliente con su estado agrupado (procesando, necesita tu revisión, completada, con errores, cancelada). El detalle SHALL mostrar totales de filas leídas, aceptadas, rechazadas y duplicadas, y los errores por fila con columna, mensaje y acción sugerida, sin valores del archivo.

#### Scenario: Carga con observaciones
- **WHEN** Ana abre una carga completada con 2 filas rechazadas
- **THEN** ve los totales y una línea por error con el número de fila, la columna, el mensaje del catálogo y la acción sugerida

#### Scenario: Unidad desconocida
- **WHEN** una fila fue rechazada por unidad desconocida
- **THEN** la acción sugerida lleva a la configuración de anuncios

### Requirement: Seguimiento mientras se procesa
Mientras una carga esté en "validando", "lista para importar" o "procesando", su detalle SHALL actualizarse solo hasta que termine. Al completarse SHALL indicar que los indicadores del inicio ya están actualizados y que el tablero se actualiza después.

#### Scenario: Carga terminada
- **WHEN** el proceso completa la carga que Ana está mirando
- **THEN** la página muestra el resultado sin que Ana recargue y avisa cuándo se ven los datos en el tablero

### Requirement: Cargas aisladas por cliente
Una carga, su archivo, su mapeo y sus errores SHALL no existir para usuarios de otro cliente.

#### Scenario: Carga ajena
- **WHEN** Bruno pide el detalle, la confirmación, el mapeo o la cancelación de una carga del Tenant A
- **THEN** recibe "no encontrado" y la carga no cambia

### Requirement: Cliente suspendido no sube archivos
Con la suscripción suspendida, subir, mapear, confirmar y cancelar SHALL rechazarse. La lista y el detalle de cargas SHALL seguir visibles.

#### Scenario: Subir con la cuenta suspendida
- **WHEN** Ana sube un archivo con la suscripción del Tenant A suspendida
- **THEN** la carga se rechaza y se le explica que la cuenta está en solo lectura

### Requirement: Plantilla descargable
El portal SHALL ofrecer la plantilla de FL como `.xlsx` con los encabezados, una fila de ejemplo y una hoja de instrucciones. Un archivo armado con esa plantilla SHALL reconocerse sin mapeo.

#### Scenario: Descargar y usar la plantilla
- **WHEN** Ana descarga la plantilla, la completa y la sube
- **THEN** la carga queda en "requiere confirmación" con el mapeo de la plantilla
