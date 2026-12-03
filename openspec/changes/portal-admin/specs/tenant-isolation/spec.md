# Spec Delta

## MODIFIED Requirements

### Requirement: Toda tabla con datos de clientes lleva tenant_id
Toda tabla que almacene datos de un cliente SHALL tener una columna `tenant_id` no nula. Solo quedan exceptuadas las tablas globales: catálogos de sistema (estados, tipos, fuentes), planes, configuración de plataforma, auditoría de plataforma (acciones de administración que no pertenecen a ningún cliente, como cambios de ajustes y de planes), tipos de cambio diarios y cuentas de usuario. Las cuentas de usuario no tienen `tenant_id` porque un usuario puede pertenecer a varios tenants, y tienen su propio filtro (ver "Membresías visibles para resolver el tenant").

#### Scenario: Tabla de cliente sin tenant_id
- **WHEN** se inspecciona el esquema desplegado
- **THEN** toda tabla de `ops`, `analytics` y `staging` fuera de la lista de tablas globales tiene `tenant_id` NOT NULL
