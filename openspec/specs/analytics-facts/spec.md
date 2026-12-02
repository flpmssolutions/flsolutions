# analytics-facts Specification

## Purpose
Define cómo se almacenan los hechos analíticos del MVP (noches de estadía, disponibilidad diaria, tipos de cambio y KPIs) para que los indicadores se calculen en SQL de forma correcta, reproducible y sin doble conteo.

## Requirements

### Requirement: Una fila por reserva y noche
La base SHALL guardar una fila por reserva y noche de estadía, única por reserva y fecha, con check-in inclusivo y check-out exclusivo. Cada noche SHALL referenciar la reserva y la unidad del mismo tenant.

#### Scenario: Reserva de tres noches
- **GIVEN** una reserva con check-in el 10 y check-out el 13
- **WHEN** se generan sus noches
- **THEN** existen exactamente las noches 10, 11 y 12

#### Scenario: Noche duplicada
- **WHEN** se intenta insertar dos veces la misma reserva y fecha
- **THEN** la operación falla por violación de unicidad

### Requirement: Montos por noche separados y en moneda original
Cada noche SHALL guardar por separado ingreso de alojamiento, descuentos, impuestos y comisión, en la moneda original, junto con la tasa de cambio usada y su tipo cuando se convierta. Los montos SHALL no sobrescribirse con valores convertidos.

#### Scenario: Noche con impuestos
- **WHEN** una noche tiene 100 de alojamiento y 21 de impuestos en ARS
- **THEN** se guardan como dos montos distintos con moneda ARS

### Requirement: Marca de monto estimado
Cuando el ingreso de una noche provenga de repartir el total de la reserva y no de un precio por noche informado, la noche SHALL quedar marcada como estimada, con el método de reparto usado.

#### Scenario: Fuente con solo el total
- **WHEN** las noches de una reserva se generan repartiendo el total
- **THEN** cada noche queda marcada como estimada con el método de reparto

### Requirement: Disponibilidad diaria por unidad
La base SHALL guardar una fila por unidad y fecha con uno de los estados: `available`, `occupied`, `owner_block`, `maintenance_block`, `out_of_service`.

#### Scenario: Estado de disponibilidad inválido
- **WHEN** se intenta guardar una disponibilidad con estado "closed"
- **THEN** la operación falla por violación de clave foránea

#### Scenario: Dos estados para la misma unidad y día
- **WHEN** se intenta insertar dos filas para la misma unidad y fecha
- **THEN** la operación falla por violación de unicidad

### Requirement: Política de ocupación por propiedad
Cada propiedad SHALL indicar si los bloqueos del propietario se excluyen del denominador de ocupación. Por defecto los bloqueos se reportan aparte y `out_of_service` siempre se excluye.

#### Scenario: Propiedad nueva
- **WHEN** se crea una propiedad sin indicar política
- **THEN** queda con la política por defecto

### Requirement: Tipos de cambio globales
La base SHALL guardar tipos de cambio diarios únicos por moneda origen, moneda destino, tipo de cotización (oficial, MEP u otra) y fecha de vigencia, con fuente, valor, fecha de publicación y estado de calidad. Esta tabla SHALL ser visible para todos los tenants y solo modificable por el job.

#### Scenario: Cotización MEP y oficial del mismo día
- **WHEN** se guardan USD→ARS oficial y USD→ARS MEP para la misma fecha
- **THEN** se aceptan ambas como filas distintas

#### Scenario: Portal intenta escribir cotizaciones
- **WHEN** el rol del portal intenta insertar un tipo de cambio
- **THEN** la operación falla por falta de permisos

### Requirement: KPIs por propiedad y período
La base SHALL guardar KPIs diarios y mensuales por tenant y propiedad con noches disponibles, noches ocupadas, noches en bloqueo de propietario, noches fuera de servicio, ingresos (alojamiento, descuentos, impuestos, comisión) en la moneda de reporte, indicador de montos estimados y versión de cálculo. Una sola fila por tenant, propiedad y período.

#### Scenario: Doble fila para el mismo día
- **WHEN** se intenta insertar dos KPIs diarios para la misma propiedad y fecha
- **THEN** la operación falla por violación de unicidad

### Requirement: KPIs por canal sin disponibilidad
La base SHALL guardar KPIs diarios y mensuales por tenant, propiedad y canal solo con lo que depende del canal: reservas, noches vendidas e ingresos. Estas tablas SHALL no contener noches disponibles, para que la disponibilidad no pueda sumarse más de una vez.

#### Scenario: Esquema de KPIs por canal
- **WHEN** se inspecciona la tabla de KPIs diarios por canal
- **THEN** no tiene columnas de noches disponibles ni de bloqueos

### Requirement: Consultas eficientes por tenant y fecha
Las tablas de noches, disponibilidad y KPIs SHALL tener un índice que empiece por `tenant_id` seguido de la fecha.

#### Scenario: Índices presentes
- **WHEN** se inspecciona el esquema desplegado
- **THEN** cada una de esas tablas tiene un índice con `tenant_id` y la columna de fecha como primeras claves
