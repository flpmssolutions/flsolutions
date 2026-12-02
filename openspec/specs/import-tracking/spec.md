# import-tracking Specification

## Purpose
Registra cada carga de archivo de un cliente de punta a punta: su estado, cada transición, los errores por fila, las filas en espera de validación y la procedencia de cada registro normalizado, para que la importación sea repetible y auditable.

## Requirements

### Requirement: Catálogo de 12 estados de carga
La base SHALL tener un catálogo con exactamente estos estados de carga: pendiente, recibida, analizando, requiere mapeo, requiere confirmación, validando, lista para importar, procesando, completada con observaciones, completada, fallida, cancelada. Toda carga SHALL estar siempre en uno de ellos.

#### Scenario: Estado inexistente
- **WHEN** se intenta asignar a una carga un estado que no está en el catálogo
- **THEN** la operación falla por violación de clave foránea

### Requirement: Grupo de UI por estado
Cada estado de carga SHALL pertenecer a un único grupo visible para el usuario: procesando, necesita tu revisión, completada, con errores o cancelada.

#### Scenario: Agrupación de estados
- **WHEN** se consulta el catálogo
- **THEN** "requiere mapeo" y "requiere confirmación" pertenecen a "necesita tu revisión"; "completada" y "completada con observaciones" a "completada"; "fallida" a "con errores"; "cancelada" a "cancelada"; el resto a "procesando"

### Requirement: Datos de cada carga
Cada carga SHALL registrar tenant, fuente de datos, usuario que la subió, nombre de archivo, ruta en Blob Storage, hash del archivo, versión de mapeo usada, totales (filas leídas, aceptadas, rechazadas, duplicadas) y fechas de creación y de última transición.

#### Scenario: Carga registrada
- **WHEN** se registra una carga nueva
- **THEN** queda en estado "pendiente" con tenant, fuente, usuario, archivo, ruta y hash informados

### Requirement: Transiciones de estado auditadas
Cada cambio de estado de una carga SHALL quedar registrado con estado anterior, estado nuevo, fecha y actor (usuario o sistema).

#### Scenario: Carga que avanza
- **WHEN** una carga pasa de "recibida" a "analizando"
- **THEN** existe un registro de historial con ambos estados, la fecha y el actor

### Requirement: Rechazo por falta de ID de origen
Una carga cuyo mapeo no tenga columna de ID de origen SHALL terminar en "fallida" con un código de error específico de "sin ID de origen", sin que se registren filas en la zona de espera.

#### Scenario: Mapeo sin ID de origen
- **WHEN** se rechaza una carga porque su mapeo no tiene ID de origen
- **THEN** la carga queda "fallida" con el código de error de ID de origen faltante y no tiene filas en staging

### Requirement: Mapeo versionado con ID de origen obligatorio
Cada mapeo aprobado SHALL guardarse como una versión inmutable asociada a tenant y fuente, e indicar cuál columna del archivo es el ID de origen.

#### Scenario: Cambio de mapeo
- **GIVEN** un mapeo en su versión 1 usado por cargas anteriores
- **WHEN** el usuario corrige el mapeo
- **THEN** se crea la versión 2 y las cargas anteriores siguen apuntando a la versión 1

### Requirement: Errores por fila
Cada fila rechazada SHALL registrarse con número de fila, columna, código de error, mensaje seguro (sin datos personales) y acción sugerida, asociada a su carga.

#### Scenario: Fecha inválida
- **WHEN** una fila tiene una fecha de check-in que no se puede interpretar
- **THEN** existe un error asociado a la carga con el número de fila, la columna y un código de fecha inválida

### Requirement: Zona de espera de filas importadas
Las filas ya mapeadas y aún no integradas SHALL guardarse en la zona de espera con tenant, carga, número de fila de origen, huella técnica de la fila, columnas canónicas y estado de validación.

#### Scenario: Fila en espera
- **WHEN** una fila mapeada entra a la zona de espera
- **THEN** queda con su carga, su fila de origen, su huella y estado de validación "pendiente"

### Requirement: Procedencia de cada registro normalizado
Cada reserva normalizada SHALL conservar la carga, la fila de origen, la fecha de importación y la versión de mapeo de su última actualización.

#### Scenario: Reserva actualizada por una segunda carga
- **GIVEN** una reserva creada por la carga 1
- **WHEN** la carga 2 trae la misma reserva modificada
- **THEN** la reserva apunta a la carga 2, su fila de origen y la versión de mapeo de la carga 2
