# Design

## Context

El portal se conecta como `app_portal`, que tiene `SELECT`, `INSERT` y `UPDATE` sobre `ops` y ningún `DELETE`. El RLS filtra por el tenant de la sesión, así que una propiedad, unidad o usuario de otro cliente simplemente "no existe" para la consulta.

## Decisions

### D1. Reglas en `FLSolutions.Core/Config`, páginas delgadas
`PropertyService`, `UserService` y `PreferencesService` validan y devuelven `OpResult` con un mensaje para el usuario. Las páginas hacen el pedido, guardan el mensaje en `TempData` y redirigen (recargar no repite el envío).

### D2. Permisos por rol en dos capas
La carpeta `/Configuracion` exige la política `TenantAdmin`. Además, la invitación valida el rol dentro del procedimiento (D4) y el cambio de monedas lo comprueba en el handler, porque `/Preferencias` es de todos.

### D3. Pedidos de recálculo en una tabla
El portal tiene `DENY EXECUTE` sobre los procedimientos de cálculo. Cuando un cambio altera los números (unidad creada, activada o desactivada; propiedad activada o desactivada; política de ocupación) inserta una fila en `ops.recalc_request` dentro de la misma transacción. `app_job` tiene `UPDATE` para cerrarlas.
- *Alternativa descartada:* un procedimiento `EXECUTE AS OWNER` que recalcule en el momento. Deja al portal disparando cálculos pesados dentro de un pedido web.

### D4. Invitación por procedimiento `EXECUTE AS OWNER`
El portal no ve cuentas de usuario de otros clientes. Si el email invitado ya existe en otro cliente, un `INSERT` directo fallaría por el índice único y revelaría que ese email está registrado. `ops.usp_membership_invite` busca o crea la cuenta, crea o reactiva la membresía y audita. Como corre como owner, valida por su cuenta que el usuario de la sesión sea administrador activo del tenant de la sesión.

Las cuentas invitadas nacen sin `entra_object_id`; por eso la columna acepta `NULL` y la unicidad pasa a un índice filtrado. "Invitación pendiente" es `last_login_at_utc IS NULL`; el ingreso lo completa.

### D5. Último administrador
`UserService` lee las membresías del cliente con `UPDLOCK, HOLDLOCK` en una transacción serializable y rechaza el cambio si dejaría cero administradores activos (rol `admin`, membresía activa y cuenta activa). Dos administradores que se degradan entre sí a la vez no pueden dejar la cuenta vacía.

### D6. Unidades contratadas
Tope = `subscription.contracted_units` o, si es `NULL`, `subscription_plan.max_units`; sin ninguno, no hay tope. Se cuentan las unidades activas de todo el cliente, con bloqueo, dentro de la transacción del alta. Reactivar una unidad pasa por la misma comprobación. Las existentes nunca se tocan.

### D7. Listas cerradas
Zona horaria y moneda se eligen de listas fijas (`ConfigCatalog`); el país, del catálogo `analytics.country`. Lo que no está en la lista se rechaza en el servidor.

### D8. Vínculos de anuncios: se mueven, no se borran
El portal no tiene `DELETE`. Vincular un anuncio que ya existe (mismo canal y mismo texto) lo mueve a la unidad elegida.

## Risks / Trade-offs

- **DacFx recrea `security.policy_ops` al agregar una tabla a la policy.** Durante ese instante del deploy no hay RLS sobre `ops`. En prod el deploy tiene que hacerse con el portal detenido o en una ventana sin usuarios. Queda anotado en `CLAUDE.md`.
- **`max_users` del plan no se aplica.** No fue parte de lo acordado; queda como pendiente.
- **No se envía ningún mail de invitación.** La persona invitada entra con ese email cuando exista el ingreso real.
