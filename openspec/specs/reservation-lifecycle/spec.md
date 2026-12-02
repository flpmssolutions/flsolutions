# reservation-lifecycle Specification

## Purpose
Define cómo se identifica una reserva, qué estados puede tener, cómo se registra su historia y cómo el sistema mantiene actualizado su estado efectivo por fechas aunque el cliente no suba un archivo nuevo.

## Requirements

### Requirement: Identidad por ID de origen
Una reserva SHALL ser única por tenant, sistema de origen e ID de origen. Además SHALL tener un ID interno autogenerado y guardar la huella técnica de la fila que la originó.

#### Scenario: Misma reserva en dos cargas
- **GIVEN** una reserva de Airbnb con ID de origen "HM123" en el tenant A
- **WHEN** se intenta insertar otra reserva de Airbnb con "HM123" en el tenant A
- **THEN** la operación falla por violación de unicidad

#### Scenario: Mismo ID en distinto tenant
- **WHEN** el tenant B tiene una reserva de Airbnb con ID de origen "HM123"
- **THEN** se acepta, porque la unicidad es por tenant

### Requirement: Catálogo de estados de reserva
La base SHALL tener un catálogo con exactamente cinco estados de reserva: `confirmed` (Confirmada), `in_house` (In-House), `completed` (Completada), `cancelled` (Cancelada) y `no_show` (No-show).

#### Scenario: Estado fuera del catálogo
- **WHEN** se intenta guardar una reserva con estado "pending_payment"
- **THEN** la operación falla por violación de clave foránea

### Requirement: Estado de la fuente y estado efectivo
Cada reserva SHALL guardar por separado el estado informado por la fuente y el estado efectivo, junto con el origen del estado efectivo ("archivo" o "sistema"). Los KPIs y vistas SHALL usar el estado efectivo.

#### Scenario: Reserva recién importada
- **WHEN** se importa una reserva con estado de fuente `confirmed` y fechas futuras
- **THEN** su estado efectivo es `confirmed` con origen "archivo"

### Requirement: Una reserva ocupa una unidad
Cada reserva SHALL estar asociada a una sola unidad y a la propiedad de esa unidad, ambas del mismo tenant. Check-out SHALL ser posterior a check-in.

#### Scenario: Fechas invertidas
- **WHEN** se intenta guardar una reserva con check-out igual o anterior al check-in
- **THEN** la operación falla por restricción de verificación

### Requirement: Paso automático a In-House
El sistema SHALL cambiar el estado efectivo de `confirmed` a `in_house` cuando la fecha actual en la zona horaria de la propiedad sea igual o posterior al check-in y anterior al check-out, sin esperar un archivo nuevo.

#### Scenario: Llega el día del check-in
- **GIVEN** una reserva `confirmed` con check-in el lunes y check-out el miércoles
- **WHEN** el proceso de estados corre el lunes o el martes (hora de la propiedad)
- **THEN** su estado efectivo pasa a `in_house` con origen "sistema"

### Requirement: Paso automático a Completada
El sistema SHALL cambiar el estado efectivo de `confirmed` o `in_house` a `completed` cuando la fecha actual en la zona horaria de la propiedad sea igual o posterior al check-out.

#### Scenario: Pasa el check-out sin archivo nuevo
- **GIVEN** un archivo subido el lunes con una reserva `in_house` cuyo check-out es el miércoles
- **WHEN** el miércoles no se sube ningún archivo y corre el proceso de estados
- **THEN** su estado efectivo pasa a `completed` con origen "sistema"

#### Scenario: Reserva confirmada que nunca se marcó In-House
- **GIVEN** una reserva `confirmed` cuyo check-out ya pasó
- **WHEN** corre el proceso de estados
- **THEN** su estado efectivo pasa directamente a `completed`

### Requirement: Estados terminales no se derivan
El proceso automático SHALL no cambiar nunca una reserva en `cancelled`, `no_show` ni `completed`, y SHALL no generar esos dos primeros estados por sí mismo.

#### Scenario: Cancelada con fechas pasadas
- **GIVEN** una reserva `cancelled` cuyo check-out ya pasó
- **WHEN** corre el proceso de estados
- **THEN** sigue `cancelled`

### Requirement: El dato de la fuente prevalece
Cuando una carga informa un estado para una reserva, ese estado SHALL reemplazar al estado efectivo derivado, con origen "archivo". Si el estado informado es `confirmed` o `in_house`, el proceso automático SHALL volver a aplicar las reglas de fechas.

#### Scenario: Archivo posterior informa cancelación
- **GIVEN** una reserva con estado efectivo `completed` derivado por el sistema
- **WHEN** una carga nueva la informa como `cancelled`
- **THEN** su estado efectivo pasa a `cancelled` con origen "archivo"

#### Scenario: Archivo viejo informa confirmada con fechas pasadas
- **WHEN** una carga informa como `confirmed` una reserva cuyo check-out ya pasó
- **THEN** tras el proceso de estados su estado efectivo es `completed` con origen "sistema"

### Requirement: Momento de ejecución del proceso de estados
El proceso de estados SHALL ejecutarse después de cada carga integrada y en el job nocturno, operando de a un tenant. Ejecutarlo dos veces seguidas SHALL no producir cambios ni registros de historial adicionales.

#### Scenario: Doble ejecución
- **WHEN** el proceso de estados corre dos veces seguidas en el mismo día para el mismo tenant
- **THEN** la segunda ejecución no modifica reservas ni agrega historial

### Requirement: Historial de estados
Cada cambio de estado efectivo SHALL registrarse en el historial con estado anterior, estado nuevo, origen ("archivo" o "sistema"), fecha del cambio en origen si existe, fecha de registro y, si vino de un archivo, la carga correspondiente.

#### Scenario: Cambio automático registrado
- **WHEN** el sistema pasa una reserva de `in_house` a `completed`
- **THEN** existe un registro de historial con esos estados, origen "sistema" y sin carga asociada
