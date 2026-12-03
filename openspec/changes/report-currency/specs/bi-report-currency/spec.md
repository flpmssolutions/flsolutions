# Spec Delta

## Purpose

Permite que cada cliente vea los montos de Power BI en su Moneda 1 (por defecto) o en su Moneda 2, convertidos con el dólar oficial del día de cada noche o con el de hoy, con la conversión hecha en SQL.

## ADDED Requirements

### Requirement: Monedas de reporte por cliente
Cada tenant SHALL tener dos monedas de reporte distintas: Moneda 1 (por defecto `ARS`) y Moneda 2 (por defecto `USD`). La base SHALL publicarlas para Power BI, una fila por moneda con su número (1 o 2).

#### Scenario: Cliente nuevo
- **WHEN** se da de alta un tenant sin indicar monedas de reporte
- **THEN** su Moneda 1 es ARS y su Moneda 2 es USD

#### Scenario: Monedas iguales
- **WHEN** se intenta poner la misma moneda como Moneda 1 y Moneda 2
- **THEN** la base rechaza el cambio

### Requirement: Montos convertidos en las vistas de Power BI
Las vistas de KPIs diarios, KPIs diarios por canal y reservas mensuales SHALL incluir cada monto convertido a la Moneda 1 y a la Moneda 2 con la cotización oficial vigente el día de la estadía, y también con la cotización oficial vigente hoy. La cotización vigente SHALL ser la última publicada en esa fecha o antes, directa o inversa, sin las marcadas como sospechosas. Sin cotización aplicable, el monto convertido SHALL quedar vacío.

#### Scenario: Cotización de cada noche
- **GIVEN** una propiedad en ARS de un cliente con Moneda 2 EUR, cotización oficial EUR→ARS 1000 desde el 1/4 y 1100 desde el 1/5
- **WHEN** hay 200.000 ARS de alojamiento en noches de abril y 110.000 ARS en una noche de mayo
- **THEN** el alojamiento en Moneda 2 suma 300 (200 + 100)

#### Scenario: Cotización de hoy
- **GIVEN** la misma propiedad y una cotización oficial EUR→ARS de 2000 publicada ayer (y otra futura que no cuenta)
- **WHEN** se piden los montos a cotización de hoy
- **THEN** los 310.000 ARS equivalen a 155 en Moneda 2

#### Scenario: Moneda de la propiedad igual a la de reporte
- **WHEN** la Moneda 1 es la misma que la de la propiedad
- **THEN** el monto en Moneda 1 es igual al original

### Requirement: Filtros de moneda y cotización en Power BI
El reporte SHALL tener, en cada página con montos, un filtro "Moneda" (las monedas de reporte del cliente) y un filtro "Cotización" (oficial del día de cada noche u oficial de hoy), sincronizados entre páginas. Por defecto SHALL mostrar la Moneda 1 a la cotización de cada noche.

#### Scenario: Cliente elige dólares a valor de hoy
- **WHEN** un cliente elige Moneda "USD" y Cotización "Oficial de hoy"
- **THEN** ingresos, ADR, RevPAR, comisiones, precio por reserva y montos por canal se muestran en USD convertidos con la cotización oficial de hoy
