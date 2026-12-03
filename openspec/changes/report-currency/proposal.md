# Proposal

## Why

En Power BI Desktop (sin el rol Cliente) se ven los dos clientes de prueba juntos, uno en ARS y otro en USD, y las medidas de plata quedaban en blanco para no sumar monedas distintas. Además, el usuario quiere que cada cliente elija ver sus montos en su moneda principal (normalmente pesos) o en dólares, y con qué cotización.

## What Changes

- Cada cliente tiene dos **monedas de reporte**: `ops.tenant.report_currency_1` ("Moneda 1", por defecto, `ARS`) y `report_currency_2` ("Moneda 2", `USD`). Así no queda atado a pesos: otro país configura su moneda 1.
- Función `analytics.fn_fx_factor`: factor de conversión con la cotización vigente en una fecha (directa o inversa, sin las `suspect`).
- Las vistas `bi.kpi_daily`, `bi.kpi_channel_daily` y `bi.reservation_monthly` suman los montos convertidos a las dos monedas con el **dólar oficial**, en dos versiones:
  - `_1` / `_2`: cotización del **día de cada noche** (la opción por defecto, el criterio contable).
  - `_1_today` / `_2_today`: cotización de **hoy** ("moneda constante").
- Vista nueva `bi.report_currency` (cliente → moneda 1 y 2) para el filtro de Power BI.
- Power BI: filtros **Moneda** y **Cotización** sincronizados en Resumen, Reservas y Canales. Las medidas de plata eligen la columna; la conversión la hace SQL.

## Capabilities

### New Capabilities
- `bi-report-currency`: monedas de reporte por cliente y montos convertidos en las vistas de Power BI.

## Impact

- **Base:** `ops/Tables/tenant.sql` (2 columnas al final), `analytics/Functions/fn_fx_factor.sql` (nueva), `bi/Views/report_currency.sql` (nueva) y las 3 vistas `bi` mencionadas.
- **Tests:** clase nueva `test_report_currency`.
- **Power BI:** columnas nuevas, tablas `bi report_currency` y `Cotización`, RLS, medidas de plata y fila de filtros en el generador de páginas.
- Fuera de alcance: cotización MEP en el reporte (el usuario eligió oficial), fecha de pago (no hay pagos en el MVP) y ajuste por inflación. `bi.kpi_monthly` y `bi.kpi_channel_monthly` no se convierten porque el modelo no las usa para montos.
