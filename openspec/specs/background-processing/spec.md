# background-processing Specification

## Purpose

Define el proceso en segundo plano que ejecuta el trabajo pendiente de cada cliente (cargas confirmadas, pedidos de recálculo y pasada diaria) con la identidad del job y sin apagar nunca el aislamiento entre clientes.

## Requirements

### Requirement: Identidad del job y un cliente por vez
El proceso SHALL conectarse con la identidad del job y SHALL trabajar de a un cliente por vez, con ese cliente fijado en la sesión de la base. La lista de clientes con trabajo pendiente SHALL devolver solo identificadores de cliente, y ni el portal ni Power BI SHALL poder ejecutarla.

#### Scenario: Trabajo de dos clientes
- **GIVEN** el Tenant A tiene una carga confirmada y el Tenant B un pedido de recálculo
- **WHEN** corre el proceso
- **THEN** atiende cada cliente en una sesión propia con su tenant fijado, y ninguna escritura de uno toca datos del otro

#### Scenario: El portal pide la lista
- **WHEN** la identidad del portal ejecuta la lista de trabajo pendiente
- **THEN** la base lo rechaza por falta de permiso

### Requirement: Trabajo pendiente
La lista de trabajo SHALL incluir solo clientes activos que tengan cargas en "validando" o "lista para importar", o pedidos de recálculo pendientes. Las cargas en otros estados SHALL no tomarse.

#### Scenario: Carga esperando mapeo
- **WHEN** el Tenant A solo tiene una carga en "requiere mapeo"
- **THEN** el Tenant A no aparece en la lista de trabajo

#### Scenario: Cliente inactivo
- **WHEN** un cliente inactivo tiene un pedido de recálculo pendiente
- **THEN** no aparece en la lista de trabajo

### Requirement: Lectura del archivo a la zona de espera
Para una carga en "validando", el proceso SHALL leer el archivo guardado con la versión de mapeo de la carga y SHALL dejar sus filas en la zona de espera, sin datos personales del huésped, y los valores ilegibles como errores de lectura (fila, columna y código, nunca el valor). Volver a procesar una carga SHALL reemplazar lo que dejó el intento anterior.

#### Scenario: Fecha ilegible
- **WHEN** una fila tiene "31/02/2026" como fecha de entrada
- **THEN** la fila llega sin fecha de entrada y con un error `invalid_date` en la columna de entrada

#### Scenario: Reintento
- **WHEN** el proceso se corta después de leer el archivo y vuelve a tomar la carga
- **THEN** la zona de espera queda con una sola copia de cada fila

#### Scenario: Archivo que ya no está
- **WHEN** el archivo de una carga confirmada no se encuentra
- **THEN** la carga queda fallida con el código `invalid_file` y el proceso sigue con el resto

### Requirement: Errores de lectura conservados al validar
La validación SHALL conservar los errores `invalid_date` e `invalid_amount` que dejó la lectura. La fila con uno de esos errores SHALL quedar inválida, SHALL no recibir además "dato obligatorio vacío" sobre la misma celda y SHALL no duplicar el error al revalidar. Los demás errores SHALL recalcularse en cada validación.

#### Scenario: Revalidar
- **GIVEN** una carga con un error de lectura en la fila 1 y una unidad desconocida en la fila 2
- **WHEN** se valida dos veces
- **THEN** queda un solo error en cada fila, la fila 1 sigue inválida y las filas sin errores quedan válidas

### Requirement: Validación e importación de corrido
Después de leer el archivo, el proceso SHALL validar la carga y, si queda lista para importar, SHALL importarla sin pedir otra confirmación. El resultado SHALL ser el que definen las reglas de importación: completada, completada con observaciones o fallida.

#### Scenario: Carga con filas rechazadas
- **WHEN** el proceso toma una carga con 10 filas, 2 con errores
- **THEN** importa las 8 válidas y la carga termina "completada con observaciones" con los 2 errores listados

#### Scenario: Ninguna fila válida
- **WHEN** todas las filas tienen errores
- **THEN** la carga termina fallida y no se importa nada

### Requirement: Un fallo no frena a los demás
Si el trabajo de una carga o de un cliente falla, el proceso SHALL dejar esa carga fallida con un mensaje seguro (sin detalles internos), registrar el detalle técnico en el log y seguir con el resto.

#### Scenario: Error inesperado
- **WHEN** la importación de una carga del Tenant A falla por un error inesperado
- **THEN** esa carga queda fallida con `processing_error`, no queda ningún cambio a medias y la carga del Tenant B se procesa igual

### Requirement: Pedidos de recálculo atendidos
El proceso SHALL atender los pedidos de recálculo pendientes. Una unidad o propiedad desactivada SHALL dejar de contar como disponible desde hoy, en la zona horaria de la propiedad, sin tocar su historia ni sus noches ocupadas. Una activa SHALL tener su calendario completo. Los KPIs SHALL recalcularse y el pedido SHALL quedar atendido.

#### Scenario: Desactivar una unidad
- **WHEN** Ana desactiva una unidad y el proceso atiende el pedido
- **THEN** desde hoy la unidad no suma noches disponibles, los días anteriores no cambian y el pedido queda atendido

#### Scenario: Pedido ya atendido
- **WHEN** el proceso recibe un pedido que ya no está pendiente
- **THEN** no recalcula nada

#### Scenario: Pedido que falla
- **WHEN** el recálculo de un pedido falla
- **THEN** no queda ningún cambio a medias, el pedido queda fallido con el motivo y no se reintenta solo

### Requirement: Pasada diaria
Una vez por día, para cada cliente activo, el proceso SHALL actualizar el estado efectivo de las reservas por fecha, extender el calendario de las unidades activas hasta 12 meses después de hoy y recalcular los KPIs. Repetir la pasada el mismo día SHALL no cambiar nada.

#### Scenario: Una reserva llega a su check-in
- **GIVEN** una reserva confirmada con check-in hoy
- **WHEN** corre la pasada diaria
- **THEN** la reserva queda In-House con un registro de historial de origen "sistema"

#### Scenario: Pasada repetida
- **WHEN** la pasada diaria corre dos veces el mismo día
- **THEN** la segunda no cambia estados, calendario ni KPIs

### Requirement: Solo el job ejecuta los procedimientos de cálculo
Ni el portal ni Power BI SHALL poder ejecutar los procedimientos que leen cargas, validan, importan, derivan estados, reconstruyen calendarios, atienden pedidos de recálculo o recalculan KPIs.

#### Scenario: El portal intenta derivar estados
- **WHEN** la identidad del portal ejecuta la derivación de estados por fecha
- **THEN** la base lo rechaza por falta de permiso

### Requirement: Aviso para actualizar el tablero
Al terminar una carga con reservas nuevas o cambiadas, el proceso SHALL pedir la actualización del tablero de ese cliente. En desarrollo el pedido SHALL solo registrarse en el log.

#### Scenario: Carga completada en dev
- **WHEN** el proceso completa una carga en el ambiente de desarrollo
- **THEN** el log registra el pedido de actualización del tablero para ese cliente y no se llama a ningún servicio externo
