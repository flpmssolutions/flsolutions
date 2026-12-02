# Design

## Context

Ver `proposal.md`. El modelo de Power BI está en `powerbi/` como Power BI Project (TMDL + PBIR) y se edita con Power BI Desktop cerrado. El RLS de Power BI filtra por `tenant_id` en cada tabla.

## Decisions

### D1. `bi.guest_mix` con dos niveles y "Otros"
- Base: perfiles de reservas que no están canceladas ni son no-show.
- Columnas: `tenant_id`, `property_id`, `period_type` (`month` | `year`), `period_start` (primer día del mes o del año), `dimension` (`country` | `age_band`), `dimension_value` (código u `other`), `dimension_label` (nombre en español u "Otros"), `sort_order` y `reservations_count`.
- En cada nivel: un grupo ≥ umbral se publica con su nombre; los grupos < umbral se suman en `other` y ese total se publica solo si es ≥ umbral. El umbral sigue saliendo de `ops.platform_setting`.
- `period_start` se relaciona con el calendario de Power BI, y la fila anual cae en el 1 de enero.
- **Medida de Power BI:** si el filtro de fechas cubre años calendario completos, usa las filas `year`; si no (un mes, un rango parcial o un eje mes a mes), usa las filas `month`. Así siempre muestra el máximo detalle permitido.
- **Alternativa descartada:** solo anual. El usuario quiere poder ver meses.
- **Alternativa descartada:** bajar el umbral. Aumenta el riesgo de reidentificación; el usuario aceptó mantener 5.

### D2. `bi.reservation_monthly`
- Una fila por combinación de tenant, propiedad, canal, mes de check-in, resultado, banda de duración y banda de anticipación.
- Ingreso y comisión: suma de las noches convertidas (`monto × tasa` cuando la moneda difiere de la de la propiedad, igual que los KPIs). Canceladas y no-show no tienen noches, así que dan 0.
- El resultado (`stay` | `cancelled` | `no_show`) sale del estado efectivo, con etiquetas en español.
- Bandas con columnas de orden (`stay_length_order`, `lead_time_order`).
- No incluye datos de huéspedes (ni grupo ni nacionalidad), así que no necesita umbral.

### D3. Catálogo `analytics.country`
- Tabla global (sin `tenant_id` y sin RLS), con el mismo patrón que los demás catálogos: `MERGE` en `Seed.Catalogs.sql` y `DENY` de escritura a portal y job.
- Unos 50 países frecuentes en turismo receptivo de Argentina. Se puede ampliar sin cambiar el esquema.

### D4. Retiro de `bi.guest_mix_monthly`
- Se borra del proyecto. DacFx no borra objetos que no están en el proyecto (`DropObjectsNotInSource` = false), así que en dev se elimina a mano y en prod nunca existió con datos.

### D5. Power BI
- Tablas nuevas `bi guest_mix` y `bi reservation_monthly`, con relaciones a `bi property` y a `Calendario` y permisos de RLS.
- Las páginas se generan con un script (PBIR):
  - **Inicio:** logo de texto "FL" e índice de botones de navegación.
  - **Resumen:** se conserva.
  - **Reservas:** tarjetas, duración, precio por reserva, origen y edad de huéspedes, anticipación y cancelaciones.
  - **Canales:** participación, ADR, comisión % e ingreso neto por canal.
- Cada página tiene un botón "Inicio".
- El logo es texto mientras no haya un archivo de logo. Cuando el usuario lo pase, se reemplaza por una imagen.

## Risks / Trade-offs

- [Mirar meses muestra más "Otros" que mirar años] → Es el costo del umbral. Se explica en el texto de la sección.
- [La fila anual y la mensual pueden combinarse para inferir grupos chicos (anual − suma de meses visibles)] → El resultado es como mucho un total de varios países juntos, nunca un país con menos de 5 en un mes. Se acepta.
- [Los botones de navegación y las propiedades de formato de PBIR no están documentados del todo] → Se verifica abriendo en Desktop y se ajusta con capturas.
