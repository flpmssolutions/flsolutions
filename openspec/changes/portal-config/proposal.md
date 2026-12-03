# Proposal

## Why

Hasta ahora las propiedades, las unidades, los anuncios vinculados y los usuarios de un cliente solo se podían cargar por SQL. Sin esas pantallas un piloto no puede prepararse solo para su primera carga. Es el segundo de los cuatro cambios del portal y va antes que las cargas porque una carga necesita unidades para resolver.

## What Changes

- **Propiedades** (solo administradores): alta, edición y activar/desactivar. La moneda y la zona horaria quedan bloqueadas cuando la propiedad tiene reservas.
- **Unidades**: alta, edición y activar/desactivar, respetando las unidades contratadas (tope de la suscripción o, si no está cargado, del plan). Reactivar cuenta como un alta.
- **Anuncios vinculados**: indicar a qué unidad corresponde el título de un anuncio de un canal. Un anuncio ya vinculado se mueve a la unidad elegida.
- **Usuarios** (solo administradores): invitar por email, cambiar rol y habilitar/deshabilitar. No se puede dejar la cuenta sin ningún administrador activo. Todo queda en `ops.audit_event`.
- **Preferencias**: cada usuario elige la frecuencia del resumen por mail; un administrador elige la Moneda 1 y la Moneda 2 de la cuenta.
- **Nada se borra:** todo se desactiva.
- **Recálculos:** los cambios que alteran los indicadores dejan un pedido en `ops.recalc_request`; lo atiende el proceso en segundo plano (cambio `portal-uploads`).

## Capabilities

### New Capabilities
- `portal-config`: configuración de propiedades, unidades, anuncios, usuarios y preferencias desde el portal.

## Impact

- **Base:** `ops.user_account.entra_object_id` pasa a aceptar `NULL` (índice único filtrado), tabla nueva `ops.recalc_request` con RLS, procedimiento `ops.usp_membership_invite`. Clase tSQLt `test_portal_config`.
- **Código:** `FLSolutions.Core/Config`, páginas `/Configuracion/*` y `/Preferencias`, política `TenantAdmin` sobre la carpeta `/Configuracion`.
- **Fuera de alcance:** tipos de unidad, tope de usuarios del plan (`max_users`, no acordado), bloqueos manuales del calendario, borrar vínculos de anuncios y el envío real de mails de invitación.
