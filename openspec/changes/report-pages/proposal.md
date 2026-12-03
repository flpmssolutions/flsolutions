# Proposal

## Why

El tablero de Power BI tiene una sola página y le faltan datos que el usuario necesita: una página de reservas (noches promedio por reserva, precio por reserva, nacionalidad del huésped), una de canales y un índice para navegar. Además, la vista de huéspedes aplica el umbral de privacidad mes por mes, y con alojamientos chicos casi todos los grupos quedan ocultos (al Tenant B no le llega ninguna fila).

## What Changes

- **Huéspedes:** la vista `bi.guest_mix_monthly` se reemplaza por `bi.guest_mix`, que publica cada atributo (país, rango etario) a nivel **mes y año**. Los grupos por debajo del umbral se suman en "Otros", que también se oculta si no llega al umbral. Incluye nombres en español. **BREAKING** para el modelo de Power BI (cambia la tabla).
- Catálogo global nuevo `analytics.country` (código ISO → nombre en español).
- Vista nueva `bi.reservation_monthly`: reservas agregadas por propiedad, canal, mes de check-in, resultado (estadía, cancelada, no-show), duración y anticipación. Trae cantidades, noches, ingreso y comisión.
- `bi.kpi_channel_daily` y `bi.kpi_channel_monthly` suman el nombre visible del canal.
- Power BI:
  - Página **Inicio** con logo e índice de botones.
  - Páginas **Resumen** (la actual), **Reservas** y **Canales**, con botón para volver al inicio.
  - Medidas nuevas. La medida de huéspedes elige el nivel mes o año según el filtro.

## Capabilities

### New Capabilities
- `bi-reservation-views`: vistas agregadas de reservas para Power BI (duración, precio por reserva, anticipación, resultado y canal) y nombre visible del canal.

### Modified Capabilities
- `guest-data-privacy`: el requisito "Power BI sin datos individuales de huéspedes" pasa a publicar niveles mes y año y a agrupar los grupos chicos en "Otros", sin bajar el umbral.

## Impact

- **Base:**
  - `analytics/Catalogs/country.sql` y `bi/Views/guest_mix.sql` (nuevos).
  - `bi/Views/reservation_monthly.sql` (nuevo).
  - Las vistas de canal (modificadas).
  - `bi/Views/guest_mix_monthly.sql` (borrado; en dev hay que eliminar la vista vieja a mano).
  - `Seed.Catalogs.sql` y permisos.
- **Tests:** test de umbral reescrito, tests nuevos para `guest_mix` y `reservation_monthly`, y el catálogo de países en la lista de tablas globales.
- **Power BI** (`powerbi/`): tablas, relaciones, RLS, medidas y 3 páginas nuevas.
