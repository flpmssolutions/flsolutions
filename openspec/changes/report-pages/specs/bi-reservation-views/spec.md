# Spec Delta

## Purpose

Publica para Power BI reservas agregadas (sin datos de huéspedes) que permiten analizar duración de estadía, precio por reserva, anticipación y cancelaciones por canal y mes, y el nombre visible de cada canal.

## ADDED Requirements

### Requirement: Reservas agregadas por mes de check-in
La base SHALL publicar en el esquema de Power BI una vista con reservas agregadas por tenant, propiedad, canal, mes de check-in, resultado (estadía, cancelada o no-show), banda de duración y banda de anticipación, con cantidad de reservas, noches, ingreso de alojamiento y comisión en la moneda de la propiedad. Las reservas canceladas y no-show SHALL figurar con su cantidad y sin noches ni ingreso.

#### Scenario: Precio y duración promedio
- **GIVEN** dos estadías de una propiedad con check-in en marzo, una de 2 noches con alojamiento 200 y otra de 4 noches con alojamiento 600
- **WHEN** se consulta la vista para marzo
- **THEN** las estadías suman 2 reservas, 6 noches y 800 de alojamiento, de modo que el promedio es 3 noches y 400 por reserva

#### Scenario: Reserva cancelada
- **WHEN** una reserva con check-in en marzo está cancelada
- **THEN** la vista la cuenta como reserva cancelada de marzo con 0 noches y 0 de ingreso

### Requirement: Bandas de duración y anticipación
La vista de reservas SHALL clasificar cada reserva en una banda de duración (1-2, 3-4, 5-7, 8-14 y 15 o más noches) y en una banda de anticipación (0-7, 8-30, 31-60, 61-90 y más de 90 días, o "Sin dato" si falta la fecha de reserva), cada una con un orden para mostrarlas.

#### Scenario: Reserva de 5 noches hecha 40 días antes
- **WHEN** una reserva tiene 5 noches y se reservó 40 días antes del check-in
- **THEN** figura en la banda de duración "5-7 noches" y en la de anticipación "31-60 días"

### Requirement: Nombre visible del canal
Las vistas de reservas y de KPIs por canal publicadas para Power BI SHALL incluir el nombre visible del canal, además de su código.

#### Scenario: Canal Booking
- **WHEN** se consulta una fila de KPIs del canal "booking"
- **THEN** la fila incluye el nombre "Booking.com"

### Requirement: Catálogo de países
La base SHALL tener un catálogo global de países con código ISO 3166-1 alfa-2 y nombre en español, que las vistas de Power BI usen para mostrar la nacionalidad. Un código sin nombre en el catálogo SHALL mostrarse con el código.

#### Scenario: País conocido
- **WHEN** la vista de huéspedes publica el país "BR"
- **THEN** la etiqueta es "Brasil"
