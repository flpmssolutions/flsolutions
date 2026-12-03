# portal-home Specification

## Purpose

Define qué muestra el inicio del portal: los números clave, los avisos de calidad de datos, el glosario y el acceso al tablero de Power BI.

## Requirements

### Requirement: Indicadores en tarjetas, sin gráficos
El inicio SHALL mostrar ocupación, ADR, RevPAR, ingresos por alojamiento y reservas nuevas como tarjetas de número. El inicio SHALL no incluir gráficos: esos están en Power BI.

#### Scenario: Inicio con datos
- **WHEN** Ana abre el inicio
- **THEN** ve las cinco tarjetas de cada período y ningún gráfico

### Requirement: Montos en la Moneda 1 del cliente
Los montos del inicio SHALL mostrarse en la Moneda 1 del cliente, convertidos con la cotización oficial del día de cada noche, y SHALL coincidir con los que publica la vista `bi.kpi_daily`. Si en un período hay ingresos sin cotización, el inicio SHALL mostrar el ingreso de ese período sin dato.

#### Scenario: Coincidencia con Power BI
- **WHEN** se compara el último mes cerrado del inicio del Tenant A con la suma de `bi.kpi_daily` de ese mes
- **THEN** las noches disponibles, las ocupadas y el ingreso en Moneda 1 son iguales

#### Scenario: Propiedad en otra moneda
- **WHEN** un usuario del Tenant B (propiedad en USD, Moneda 1 ARS) abre el inicio
- **THEN** los montos se rotulan en ARS

#### Scenario: Ingreso sin cotización
- **WHEN** un día del período tiene ingreso y no tiene cotización aplicable
- **THEN** el ingreso, el ADR y el RevPAR del período se muestran sin dato y la ocupación se muestra igual

### Requirement: Dos comparaciones justas
El inicio SHALL comparar el mes en curso hasta ayer contra los mismos días del mes anterior, y el último mes cerrado contra el mismo mes del año anterior. La ocupación SHALL compararse en puntos porcentuales y el resto en porcentaje. Un período sin noches disponibles SHALL no usarse para comparar.

#### Scenario: A mitad de mes
- **WHEN** hoy es 14 de noviembre de 2026
- **THEN** el mes en curso va del 1 al 13 de noviembre y se compara con el 1 al 13 de octubre

#### Scenario: Primer día del mes
- **WHEN** hoy es el día 1
- **THEN** el mes en curso se muestra sin datos todavía y el último mes cerrado se muestra normalmente

#### Scenario: Mes anterior más corto
- **WHEN** hoy es 31 de marzo
- **THEN** el mes en curso (1 al 30 de marzo) se compara con febrero completo

#### Scenario: Sin período anterior
- **WHEN** el cliente no tiene noches disponibles en el período anterior
- **THEN** las tarjetas no muestran variación e indican que no hay dato anterior

### Requirement: Filtro por propiedad
Con más de una propiedad activa, el inicio SHALL permitir ver todas o una. Una propiedad que no es del cliente SHALL ignorarse.

#### Scenario: Propiedad de otro cliente
- **WHEN** Ana pide el inicio filtrado por una propiedad del Tenant B
- **THEN** ve el inicio del Tenant A con todas sus propiedades

### Requirement: Alertas de calidad de datos
El inicio SHALL avisar, con un texto que diga qué hacer, cuando: la última carga falló o terminó con filas sin importar; no hay cargas o pasaron más días que el umbral desde la última; el porcentaje de noches del mes con montos estimados supera el umbral; hay unidades activas sin reservas hace más días que el umbral; o la última carga tiene anuncios sin vincular. Los umbrales SHALL leerse de `ops.platform_setting`.

#### Scenario: Carga con observaciones
- **WHEN** la última carga del cliente terminó con filas rechazadas
- **THEN** el inicio muestra la alerta de filas sin importar

#### Scenario: Anuncio desconocido
- **WHEN** la última carga tiene filas rechazadas por unidad desconocida
- **THEN** el inicio muestra la alerta de anuncios sin vincular

#### Scenario: Montos estimados
- **WHEN** todas las noches del mes del cliente tienen montos estimados
- **THEN** el inicio muestra la alerta de montos estimados

#### Scenario: Nada para revisar
- **WHEN** ninguna condición se cumple
- **THEN** el inicio indica que todo está en orden

### Requirement: Acceso al tablero
El inicio SHALL tener el botón "Ver mi tablero completo", que abre en otra pestaña la URL configurada en `ops.platform_setting`. Si no hay una URL `https` válida, el botón SHALL mostrarse deshabilitado.

#### Scenario: Sin URL
- **WHEN** `powerbi_report_url` está vacío
- **THEN** el botón aparece deshabilitado

#### Scenario: URL inválida
- **WHEN** `powerbi_report_url` no es una dirección `https`
- **THEN** el botón aparece deshabilitado

### Requirement: Último resumen
El inicio SHALL mostrar el último resumen de `ops.ai_summary` cuyos números fueron validados. Si no hay ninguno, SHALL no mostrar ese bloque.

#### Scenario: Sin resúmenes
- **WHEN** el cliente no tiene resúmenes
- **THEN** el inicio no muestra el bloque de resumen

### Requirement: Glosario de indicadores
El portal SHALL tener una página con la definición, la fórmula y un ejemplo de cada indicador, en texto fijo, y cada tarjeta del inicio SHALL enlazar a su definición.

#### Scenario: Definiciones del inicio
- **WHEN** se abre el glosario
- **THEN** están las definiciones de ocupación, ADR, RevPAR, ingresos y reservas nuevas
