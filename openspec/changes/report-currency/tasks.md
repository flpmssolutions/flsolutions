# Tasks

## 1. Base de datos

- [x] 1.1 Agregar `report_currency_1` / `report_currency_2` al final de `ops.tenant` (D1)
- [x] 1.2 Crear `analytics.fn_fx_factor` (D3) y `bi.report_currency` (D4)
- [x] 1.3 Agregar los montos convertidos a `bi.kpi_daily`, `bi.kpi_channel_daily` y `bi.reservation_monthly` (D2, D3)
- [x] 1.4 Tests `test_report_currency` (factor, conversión por noche y de hoy, vista de monedas y permisos de Power BI, monedas distintas); suite completa en verde (112) y publish en dev

## 2. Power BI

- [x] 2.1 Modelo: columnas nuevas, tablas `bi report_currency` y `Cotización`, RLS y medidas de plata con elección de moneda y cotización
- [x] 2.2 Generador de páginas: fila con filtros Moneda y Cotización (sincronizados) y texto "Montos en …" en Resumen, Reservas y Canales
- [ ] 2.3 Verificar en Power BI Desktop: actualizar, ver ADR en ARS y USD, cambiar a "Oficial de hoy", y probar el rol Cliente con `ana@tenant-a.test` y `bruno@tenant-b.test`

## 3. Documentación

- [x] 3.1 `CLAUDE.md` y `NOVEDADES.md`
