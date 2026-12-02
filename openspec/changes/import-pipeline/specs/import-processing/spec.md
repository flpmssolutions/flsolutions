# Spec Delta

## Purpose

Lleva las filas de una carga desde la zona de espera hasta el modelo analítico: valida cada fila, integra las válidas de forma idempotente y cierra la carga con sus totales, sin depender del formato de archivo de cada canal.

## ADDED Requirements

### Requirement: Proceso en dos pasos ligado a los estados de la carga
El procesamiento de una carga SHALL hacerse en dos pasos: validación, que solo acepta una carga en "validando" y la deja en "lista para importar" o "fallida", e importación, que solo acepta una carga en "lista para importar", la pasa a "procesando" y la deja en "completada", "completada con observaciones" o "fallida". Un paso pedido sobre una carga en otro estado SHALL fallar sin modificar nada.

#### Scenario: Validar una carga en el estado correcto
- **GIVEN** una carga en "validando" con filas en staging
- **WHEN** se ejecuta la validación
- **THEN** la carga queda en "lista para importar" y cada transición queda en su historial

#### Scenario: Importar una carga que no fue validada
- **GIVEN** una carga en "validando"
- **WHEN** se ejecuta la importación
- **THEN** la operación falla con un error claro y la carga, staging y analytics quedan sin cambios

### Requirement: El proceso opera solo sobre el tenant de la sesión
Los pasos de validación e importación y el cálculo de KPIs SHALL operar únicamente sobre el tenant fijado en el contexto de la sesión, y SHALL fallar si no hay tenant fijado o si la carga pertenece a otro tenant.

#### Scenario: Sesión sin tenant
- **WHEN** se ejecuta la validación sin tenant en el contexto de la sesión
- **THEN** la operación falla y no se modifica ninguna carga

#### Scenario: Carga de otro tenant
- **GIVEN** una sesión con el tenant A
- **WHEN** se pide validar una carga del tenant B
- **THEN** la operación falla como si la carga no existiera

### Requirement: Solo el job ejecuta el proceso
Los pasos de validación e importación y el cálculo de KPIs SHALL poder ejecutarlos el rol del job y SHALL estar denegados para el rol del portal y el lector de Power BI.

#### Scenario: El portal intenta importar
- **WHEN** un usuario con el rol del portal ejecuta la importación de una carga
- **THEN** la operación falla por falta de permisos

### Requirement: Validación de datos obligatorios y formato
La validación SHALL rechazar cada fila sin ID de origen, sin check-in, sin check-out, con check-out no posterior al check-in, sin moneda o con moneda que no sea un código de tres letras, o con montos negativos. Cada rechazo SHALL registrarse con el número de fila, la columna canónica, el código de error del catálogo y su mensaje seguro.

#### Scenario: Fechas invertidas
- **WHEN** una fila tiene check-out anterior al check-in
- **THEN** la fila queda inválida y existe un error "fechas inconsistentes" con su número de fila y la columna de check-out

#### Scenario: Fila sin ID de origen
- **WHEN** una fila no tiene ID de reserva de origen
- **THEN** la fila queda inválida con el error "dato obligatorio vacío" en la columna del ID de origen

### Requirement: Validación de estado de reserva
Cada fila SHALL traer un estado ya traducido al catálogo de estados de reserva. Una fila sin estado traducido o con un código fuera del catálogo SHALL rechazarse con el error "estado desconocido".

#### Scenario: Estado sin traducir
- **WHEN** una fila trae el estado original "Pending payment" y ningún estado del catálogo
- **THEN** la fila queda inválida con el error "estado desconocido"

### Requirement: Correspondencia de unidades de origen
Cada tenant SHALL poder registrar qué unidad configurada corresponde a cada referencia de unidad o anuncio de una fuente. La validación SHALL resolver la unidad de cada fila primero por esa correspondencia y, si no existe, por coincidencia exacta con el nombre de una unidad activa del tenant, sin distinguir mayúsculas. Una fila cuya unidad no se resuelva SHALL rechazarse con el error "unidad desconocida".

#### Scenario: Anuncio registrado
- **GIVEN** una correspondencia de "Cabaña frente al lago con vista" de Airbnb a la unidad "Cabaña 1"
- **WHEN** una fila de Airbnb trae esa referencia
- **THEN** la fila queda asociada a "Cabaña 1" y a su propiedad

#### Scenario: Anuncio desconocido
- **WHEN** una fila trae una referencia que no coincide con ninguna correspondencia ni nombre de unidad
- **THEN** la fila queda inválida con el error "unidad desconocida"

#### Scenario: Correspondencia de otro tenant
- **GIVEN** una correspondencia registrada por el tenant B
- **WHEN** el tenant A importa una fila con la misma referencia
- **THEN** esa correspondencia no se usa para el tenant A

### Requirement: Filas repetidas en el mismo archivo
Si varias filas de una misma carga traen el mismo ID de origen, la validación SHALL conservar la de menor número de fila y rechazar las demás con el error "fila duplicada", contándolas como duplicadas en los totales de la carga.

#### Scenario: Reserva repetida
- **WHEN** las filas 3 y 7 de una carga traen el mismo ID de origen
- **THEN** la fila 3 sigue en proceso y la fila 7 queda rechazada como duplicada

### Requirement: Carga sin filas válidas
Si después de validar no queda ninguna fila válida, la carga SHALL terminar en "fallida" sin pasar por la importación.

#### Scenario: Todas las filas con error
- **WHEN** todas las filas de una carga son rechazadas en la validación
- **THEN** la carga queda en "fallida" con sus errores por fila y analytics no cambia

### Requirement: Alta o actualización por ID de origen
La importación SHALL crear una reserva por cada fila válida cuyo ID de origen no exista para ese tenant y fuente, y actualizar la existente en caso contrario. Las reservas existentes que no aparecen en el archivo SHALL quedar intactas.

#### Scenario: Carga parcial
- **GIVEN** un tenant con las reservas X e Y ya importadas
- **WHEN** se importa un archivo que solo trae X modificada
- **THEN** X queda actualizada e Y sigue existiendo sin cambios

### Requirement: Importación idempotente
Volver a importar filas idénticas a las ya guardadas (misma huella técnica) SHALL no modificar la reserva, sus noches ni su historial de estados.

#### Scenario: Mismo archivo dos veces
- **GIVEN** un archivo ya importado
- **WHEN** se importa de nuevo el mismo contenido en una carga nueva
- **THEN** las reservas, noches, disponibilidad e historial quedan iguales y la carga termina "completada"

### Requirement: El estado de la fuente prevalece al importar
Al importar una fila, el estado informado SHALL guardarse como estado de la fuente y como estado efectivo con origen "archivo", aunque el estado efectivo anterior hubiera sido derivado por el sistema. Si el estado efectivo cambia, SHALL registrarse en el historial con origen "archivo" y la carga. Al terminar la importación SHALL aplicarse la derivación de estados por fechas.

#### Scenario: Archivo que corrige un estado derivado
- **GIVEN** una reserva que el sistema pasó a "In-House"
- **WHEN** un archivo nuevo la informa como "No-show"
- **THEN** queda "No-show" con origen "archivo" y el cambio queda en el historial con la carga

#### Scenario: Confirmada con fechas pasadas
- **WHEN** se importa por primera vez una reserva "Confirmada" cuyo check-out ya pasó
- **THEN** la reserva termina "Completada" y el historial tiene el alta con origen "archivo" y el paso a "Completada" con origen "sistema"

### Requirement: Perfil mínimo del huésped
La importación SHALL crear o actualizar el perfil de huésped de cada reserva solo con país, ciudad de origen, rango etario, adultos y niños, cuando la fila traiga al menos uno de esos datos. Un rango etario fuera del catálogo SHALL guardarse vacío sin rechazar la fila.

#### Scenario: Fila con nacionalidad y grupo
- **WHEN** una fila trae país "BR", 2 adultos y 1 niño
- **THEN** la reserva tiene un perfil con esos tres datos y ningún otro dato del huésped

### Requirement: Noches con montos por noche
La importación SHALL regenerar las noches de cada reserva creada o modificada, una por noche de estadía, salvo para reservas con estado efectivo "Cancelada" o "No-show", que SHALL quedar sin noches. Si la fuente informa montos por noche, cada noche SHALL tener esos montos sin marca de estimación. Si informa solo totales, cada monto SHALL repartirse entre las noches según el método vigente, que sea exacto al centavo en la suma, y cada noche SHALL marcarse como estimada con el método usado.

#### Scenario: Reparto uniforme de un total
- **WHEN** se importa una reserva de 3 noches con alojamiento total 100,00 y sin precio por noche
- **THEN** las noches tienen 33,33, 33,33 y 33,34, suman 100,00 y están marcadas como estimadas con método "uniforme"

#### Scenario: Reserva que se cancela
- **GIVEN** una reserva confirmada con sus noches
- **WHEN** un archivo nuevo la informa como cancelada
- **THEN** la reserva queda sin noches

### Requirement: Conversión a la moneda de la propiedad
Cuando la moneda de la reserva difiera de la moneda de la propiedad, cada noche SHALL guardar la moneda de reporte, el tipo de cotización oficial, la tasa usada y su fecha, tomando la última cotización vigente en o antes de la fecha de estadía. Si no hay ninguna cotización aplicable, la fila SHALL rechazarse con el error "sin cotización".

#### Scenario: Reserva en USD en una propiedad en ARS
- **GIVEN** una cotización oficial USD→ARS de 1000 vigente desde ayer
- **WHEN** se importa una reserva en USD con estadía a partir de hoy en una propiedad en ARS
- **THEN** sus noches guardan los montos en USD, moneda de reporte ARS, tasa 1000, tipo oficial y la fecha de la cotización

### Requirement: Disponibilidad diaria derivada
Después de importar, la disponibilidad de cada unidad afectada SHALL recalcularse en el rango de fechas afectado: "ocupada" (con la reserva) en cada noche con una noche de reserva y "disponible" en el resto. Las filas de disponibilidad de origen "archivo" o "manual" (bloqueos) SHALL conservarse. El calendario de cada unidad activa SHALL cubrir desde el mes de su primera noche importada hasta 12 meses después de la fecha actual.

#### Scenario: Noche ocupada
- **WHEN** se importa una reserva de la unidad U con noches 10 y 11
- **THEN** U figura "ocupada" esos días con esa reserva y "disponible" el día 12

#### Scenario: Bloqueo del propietario preservado
- **GIVEN** la unidad U con un bloqueo del propietario de origen "manual" el día 20
- **WHEN** se recalcula la disponibilidad de U
- **THEN** el día 20 sigue como bloqueo del propietario

### Requirement: Cierre y totales de la carga
Al terminar, la carga SHALL registrar filas leídas, aceptadas, rechazadas y duplicadas, y la fecha de finalización. SHALL quedar "completada" si no hubo filas rechazadas, o "completada con observaciones" si hubo alguna. Cada fila de staging SHALL quedar "integrada" o "inválida".

#### Scenario: Carga con una fila rechazada
- **WHEN** se importa una carga de 10 filas con 1 rechazada por fecha inválida
- **THEN** la carga queda "completada con observaciones" con 10 leídas, 9 aceptadas y 1 rechazada

### Requirement: Fallo durante la importación
Si ocurre un error inesperado durante la importación, los cambios en analytics SHALL deshacerse por completo y la carga SHALL quedar "fallida" con el código de error "error de procesamiento".

#### Scenario: Error a mitad de la integración
- **WHEN** la importación falla después de haber actualizado algunas reservas
- **THEN** ninguna reserva queda modificada y la carga queda "fallida" con el código de error de procesamiento

### Requirement: Recálculo de KPIs al terminar
Una importación completada SHALL recalcular los KPIs del tenant para el rango de fechas afectado por las reservas creadas o modificadas.

#### Scenario: KPIs actualizados tras una carga
- **WHEN** se importa una reserva nueva con estadía en marzo
- **THEN** los KPIs diarios de esos días y el KPI mensual de marzo reflejan la reserva
