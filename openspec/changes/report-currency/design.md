# Design

## D1. Moneda 1 / Moneda 2 por cliente

Dos columnas en `ops.tenant` (al final, por el RLS): `report_currency_1` (default `ARS`) y `report_currency_2` (default `USD`), distintas entre sí. No se reutiliza `base_currency` porque un cliente argentino puede facturar en USD (como el Tenant B de prueba) y aun así querer ver pesos por defecto. La de por defecto en Power BI es siempre la Moneda 1.

## D2. Cotización: oficial, del día de cada noche o de hoy

- **Del día de cada noche (por defecto):** cada KPI diario se convierte con la cotización oficial vigente en `kpi_date`. Es el criterio contable y el que permite comparar meses entre sí.
- **De hoy:** todo el período se convierte con la última cotización oficial publicada hasta hoy (fecha local de la propiedad). Responde "cuánto vale hoy lo que facturé". Como el modelo es de importación, "hoy" es el día de la última actualización del dataset.
- No hay opción "día de pago": el MVP no tiene pagos.
- Se parte del monto ya guardado en la moneda de la propiedad (que a su vez usó la oficial de la noche), así una reserva en USD de una propiedad en ARS vuelve a USD con la misma tasa: sin diferencia.

## D3. La conversión vive en SQL

`analytics.fn_fx_factor` (TVF inline) devuelve el factor con la cotización vigente (directa o inversa, mismas reglas que `usp_reservation_rebuild_nights`). Las vistas `bi` traen 4 columnas por monto (`_1`, `_2`, `_1_today`, `_2_today`); Power BI solo elige cuál sumar. Así se cumple "los números salen de SQL" y DAX no multiplica tasas. Sin cotización aplicable el valor es NULL.

## D4. Filtros en Power BI

- `bi report_currency` (sin relaciones; RLS por `tenant_id`): columna visible `Moneda` (código), ordenada por `currency_sort` = el menor slot de ese código en todos los clientes (el modelo es único y "ordenar por columna" exige un solo valor por código).
- `Cotización`: tabla calculada estática ("Oficial del día de cada noche", "Oficial de hoy").
- Ambos filtros son de selección única, así Power BI siempre deja uno elegido (el primero). Si no hay una sola moneda elegida, las medidas usan la Moneda 1.
- `_Montos mezclados`: si la selección junta clientes con distinta moneda en el mismo slot (solo sin el rol), los montos quedan en blanco.
