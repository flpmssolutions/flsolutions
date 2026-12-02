# Spec Delta

## Purpose

Calcula en SQL los KPIs diarios y mensuales por propiedad y por canal a partir de noches, disponibilidad y reservas, con definiciones fijas y versionadas, para que el portal y Power BI muestren números correctos y recomponibles en cualquier agregación.

## ADDED Requirements

### Requirement: Recálculo por rango de fechas
El cálculo de KPIs SHALL recibir un rango de fechas y reemplazar, para el tenant de la sesión, las filas diarias de ese rango y las filas mensuales de todos los meses que el rango toca, por propiedad y por canal. Ejecutarlo dos veces con los mismos datos SHALL dar el mismo resultado.

#### Scenario: Recálculo repetido
- **WHEN** se calcula dos veces seguidas el mismo rango sin cambios en los datos
- **THEN** las filas de KPIs tienen los mismos valores y no hay filas duplicadas

#### Scenario: Rango dentro de un mes
- **WHEN** se recalcula del 10 al 12 de marzo
- **THEN** el KPI mensual de marzo se recompone con todos los días de marzo, no solo con esos tres

### Requirement: Filas diarias del calendario de cada propiedad
Cada propiedad SHALL tener una fila diaria de KPIs por cada fecha del rango en la que tenga disponibilidad registrada, aunque no haya reservas, para que una noche sin ventas cuente en el denominador.

#### Scenario: Día sin reservas
- **WHEN** una propiedad con 3 unidades disponibles no tiene ocupación un día
- **THEN** existe la fila de ese día con 3 noches disponibles y 0 ocupadas

### Requirement: Noches disponibles como denominador
Las noches disponibles de una propiedad en un día SHALL ser la cantidad de unidades con disponibilidad registrada ese día, menos las que están "fuera de servicio", y menos las que tienen bloqueo del propietario cuando la política de la propiedad excluye esos bloqueos. Las noches en mantenimiento SHALL contar como disponibles. Las noches ocupadas, en bloqueo del propietario, en mantenimiento y fuera de servicio SHALL guardarse además por separado.

#### Scenario: Unidad fuera de servicio
- **WHEN** una propiedad de 3 unidades tiene una fuera de servicio y una ocupada
- **THEN** el día tiene 2 noches disponibles, 1 ocupada y 1 fuera de servicio

#### Scenario: Bloqueo del propietario con política por defecto
- **WHEN** una unidad de una propiedad con política por defecto tiene un bloqueo del propietario
- **THEN** esa noche no cuenta como disponible y se informa como bloqueo del propietario

### Requirement: Ingresos por fecha de estadía en la moneda de la propiedad
Los ingresos diarios (alojamiento, descuentos, impuestos y comisión) SHALL ser la suma de los montos de las noches con estadía ese día, en la moneda de la propiedad, usando la tasa guardada en cada noche cuando la moneda difiera. Las reservas canceladas o no-show SHALL no aportar ingresos. Si alguna noche sumada es estimada, la fila SHALL indicar que tiene montos estimados.

#### Scenario: Ingreso de una noche estimada
- **WHEN** un día tiene una sola noche ocupada, estimada, con 33,33 de alojamiento
- **THEN** el KPI de ese día tiene 33,33 de ingreso de alojamiento y marca de montos estimados

#### Scenario: Noche en otra moneda
- **WHEN** una propiedad en ARS tiene una noche de 100 USD convertida a tasa 1000
- **THEN** el ingreso de alojamiento de ese día es 100000 ARS

### Requirement: Contadores de reservas
Cada fila diaria SHALL guardar: reservas creadas (por fecha de reserva en la zona horaria de la propiedad), reservas canceladas (por la fecha en que se registró su paso a "Cancelada"), estadías completadas y sus noches (reservas "Completada" por fecha de check-out), y la suma de días de anticipación con la cantidad de reservas que la componen (días entre la fecha de reserva y el check-in, solo para reservas con fecha de reserva conocida).

#### Scenario: Anticipación de una reserva
- **WHEN** una reserva se crea el 1 de marzo con check-in el 11 de marzo
- **THEN** el KPI del 1 de marzo suma 10 días de anticipación y 1 reserva en el denominador

#### Scenario: Reserva sin fecha de reserva
- **WHEN** una reserva no tiene fecha de reserva informada
- **THEN** no cuenta como reserva creada ni en la anticipación

### Requirement: KPIs mensuales como suma de los diarios
Cada fila mensual SHALL ser la suma de las filas diarias del mes para la misma propiedad (o propiedad y canal), y SHALL indicar montos estimados si alguna fila diaria del mes los tiene.

#### Scenario: Mes completo
- **WHEN** se suman las noches ocupadas de todos los días de marzo de una propiedad
- **THEN** el resultado es igual a las noches ocupadas del KPI mensual de marzo

### Requirement: KPIs por canal
Los KPIs por canal SHALL calcularse por propiedad, canal y día con reservas creadas, noches vendidas e ingresos de alojamiento y comisión en la moneda de la propiedad. La suma por canal de noches vendidas e ingresos de un día SHALL coincidir con las noches ocupadas y el ingreso del KPI diario de la propiedad.

#### Scenario: Dos canales el mismo día
- **WHEN** un día tiene una noche ocupada por Airbnb y otra por Booking en la misma propiedad
- **THEN** hay una fila por canal con una noche vendida cada una y el KPI de la propiedad tiene 2 noches ocupadas

### Requirement: Versión de cálculo
Cada fila de KPIs SHALL guardar la versión de las reglas de cálculo con la que se generó y la fecha de cálculo.

#### Scenario: Fila calculada
- **WHEN** se calculan los KPIs de un día
- **THEN** la fila tiene la versión de cálculo vigente y la fecha y hora del cálculo
