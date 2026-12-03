# Tasks

## 1. Base de datos

- [x] 1.1 Crear `analytics.country`, cargar países en `Seed.Catalogs.sql`, agregar `DENY` de escritura y sumarlo a la lista de tablas globales de `test_schema_rules`; verificar con build, publish y `test_schema_rules` en verde
- [x] 1.2 Crear `bi.guest_mix` (D1), borrar `bi.guest_mix_monthly` del proyecto y de la base de dev, y reescribir el test de umbral con los escenarios de la spec (grupo chico, Otros, Otros bajo el umbral, nivel anual); verificar en verde
- [x] 1.3 Crear `bi.reservation_monthly` (D2) y agregar el nombre del canal a `bi.kpi_channel_daily` y `bi.kpi_channel_monthly`, con tests de precio y duración promedio, cancelada sin noches, bandas y nombre de canal; verificar en verde
- [x] 1.4 Correr la suite completa de tSQLt y verificar `DeployReport` vacío

## 2. Power BI

- [x] 2.1 Modelo: reemplazar `bi guest_mix_monthly` por `bi guest_mix`, agregar `bi reservation_monthly` y la columna `channel_name`, con relaciones, RLS y medidas nuevas (reservas, huéspedes con elección de nivel, canales); verificar que cada campo usado exista
- [ ] 2.2 Páginas Inicio (logo e índice), Reservas y Canales, y botón "Inicio" en todas; verificar abriendo en Power BI Desktop (captura del usuario)

## 3. Documentación

- [x] 3.1 Actualizar `NOVEDADES.md` y `CLAUDE.md` (vistas `bi` nuevas, regla de privacidad mes/año con "Otros")

## Workflow follow-up

- Archivar el cambio cuando el usuario confirme las páginas en Power BI.
