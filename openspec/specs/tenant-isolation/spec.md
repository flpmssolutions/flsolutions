# tenant-isolation Specification

## Purpose
Garantiza que, dentro de una única base compartida por todos los clientes, ningún cliente pueda leer, modificar ni referenciar datos de otro, y define los accesos especiales controlados (job nocturno, administración de plataforma y Power BI).

## Requirements

### Requirement: Toda tabla con datos de clientes lleva tenant_id
Toda tabla que almacene datos de un cliente SHALL tener una columna `tenant_id` no nula. Solo quedan exceptuadas las tablas globales: catálogos de sistema (estados, tipos, fuentes), planes, configuración de plataforma, auditoría de plataforma, tipos de cambio diarios y cuentas de usuario. Las cuentas de usuario no tienen `tenant_id` porque un usuario puede pertenecer a varios tenants, y tienen su propio filtro (ver "Membresías visibles para resolver el tenant").

#### Scenario: Tabla de cliente sin tenant_id
- **WHEN** se inspecciona el esquema desplegado
- **THEN** toda tabla de `ops`, `analytics` y `staging` fuera de la lista de tablas globales tiene `tenant_id` NOT NULL

### Requirement: Lectura filtrada por el tenant de la sesión
La base SHALL devolver únicamente filas cuyo `tenant_id` coincida con el tenant fijado en el contexto de la sesión. Una sesión sin tenant fijado SHALL no ver filas de datos de clientes.

#### Scenario: Sesión del tenant A
- **GIVEN** existen reservas de los tenants A y B
- **WHEN** una sesión con el rol del portal fija el tenant A y consulta reservas
- **THEN** solo obtiene reservas del tenant A

#### Scenario: Sesión sin tenant
- **WHEN** una sesión con el rol del portal consulta cualquier tabla de clientes sin haber fijado tenant
- **THEN** obtiene cero filas

#### Scenario: Consulta por ID de otro tenant
- **GIVEN** una sesión con tenant A
- **WHEN** consulta una reserva por su ID interno que pertenece al tenant B
- **THEN** obtiene cero filas

### Requirement: Escritura bloqueada fuera del tenant de la sesión
La base SHALL rechazar inserciones o actualizaciones que dejen una fila con un `tenant_id` distinto al de la sesión, y SHALL impedir actualizar o borrar filas de otro tenant.

#### Scenario: Insertar con otro tenant_id
- **GIVEN** una sesión con tenant A
- **WHEN** intenta insertar una propiedad con `tenant_id` = B
- **THEN** la operación falla con error

#### Scenario: Mover una fila a otro tenant
- **GIVEN** una sesión con tenant A
- **WHEN** intenta actualizar el `tenant_id` de una propiedad de A a B
- **THEN** la operación falla con error

#### Scenario: Borrar una fila de otro tenant
- **GIVEN** una sesión con tenant A
- **WHEN** intenta borrar una unidad del tenant B
- **THEN** no se borra ninguna fila

### Requirement: El tenant de la sesión no se puede cambiar
Una vez fijado el tenant en una sesión, SHALL quedar en solo lectura durante esa sesión.

#### Scenario: Intento de cambiar el tenant
- **GIVEN** una sesión que ya fijó el tenant A
- **WHEN** intenta fijar el tenant B
- **THEN** la operación falla y la sesión sigue en el tenant A

### Requirement: Referencias entre tablas dentro del mismo tenant
Toda relación entre dos tablas de clientes SHALL incluir `tenant_id` en la clave foránea, de modo que una fila solo pueda referenciar filas de su mismo tenant.

#### Scenario: Unidad apuntando a propiedad de otro tenant
- **WHEN** se inserta una unidad del tenant A con el `property_id` de una propiedad del tenant B
- **THEN** la operación falla por violación de clave foránea

### Requirement: Membresías visibles para resolver el tenant
Antes de fijar un tenant, una sesión que identificó al usuario SHALL poder ver solo las membresías de ese usuario, para que el servidor resuelva a qué tenants pertenece.

#### Scenario: Usuario con dos tenants
- **GIVEN** un usuario con membresías activas en A y B
- **WHEN** la sesión fija solo el usuario y consulta membresías
- **THEN** obtiene exactamente sus dos membresías y ninguna de otros usuarios

#### Scenario: Cuentas de usuario visibles desde un tenant
- **GIVEN** una sesión con tenant A
- **WHEN** consulta cuentas de usuario
- **THEN** solo obtiene las cuentas con membresía en A

### Requirement: Roles de acceso con mínimo privilegio
La base SHALL definir roles separados para el portal, el job nocturno, el lector de Power BI y la administración de plataforma. Ninguno SHALL ser `db_owner` ni poder modificar el esquema.

#### Scenario: Rol del portal intenta alterar el esquema
- **WHEN** un usuario con el rol del portal ejecuta `ALTER TABLE` o `DROP` sobre cualquier objeto
- **THEN** la operación falla por falta de permisos

#### Scenario: Lector de Power BI intenta leer una tabla
- **WHEN** un usuario con el rol de Power BI hace `SELECT` sobre una tabla de `analytics` u `ops`
- **THEN** la operación falla; solo puede leer las vistas publicadas para Power BI

### Requirement: Job nocturno opera de a un tenant
El job nocturno SHALL procesar cada tenant fijando su contexto, sin ningún mecanismo que desactive el filtrado por tenant.

#### Scenario: Job procesando el tenant A
- **GIVEN** una sesión con el rol del job y tenant A fijado
- **WHEN** ejecuta un procedimiento de recálculo
- **THEN** solo lee y modifica filas del tenant A

### Requirement: Acceso de administración de plataforma
El rol de administración de plataforma SHALL poder leer y modificar tenants y suscripciones de todos los clientes; cada modificación SHALL quedar registrada en la auditoría con actor, tenant afectado, acción y fecha.

#### Scenario: Admin suspende una suscripción
- **WHEN** un usuario con el rol de administración cambia la suscripción del tenant B a "suspendida"
- **THEN** el cambio se aplica y existe un evento de auditoría que lo registra

### Requirement: Mapeo usuario-tenant para Power BI
La base SHALL exponer el mapeo email → tenant_id como vista derivada de usuarios y membresías activas, sin una tabla aparte que mantener sincronizada.

#### Scenario: Membresía desactivada
- **GIVEN** un usuario con membresía activa en el tenant A
- **WHEN** esa membresía pasa a inactiva
- **THEN** el par (email, A) deja de aparecer en la vista sin ningún paso adicional

### Requirement: Datos sintéticos de dos tenants en dev
El despliegue en dev SHALL poder cargar un juego de datos sintéticos con dos tenants claramente distinguibles, y ese juego SHALL no desplegarse nunca en prod.

#### Scenario: Deploy en dev
- **WHEN** se publica el proyecto con el ambiente "dev"
- **THEN** existen dos tenants sintéticos con propiedades, unidades y reservas propias

#### Scenario: Deploy en prod
- **WHEN** se publica el proyecto con el ambiente "prod"
- **THEN** no se inserta ningún dato sintético
