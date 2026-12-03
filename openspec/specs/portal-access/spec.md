# portal-access Specification

## Purpose

Define cómo entra un usuario al portal, cómo se decide con qué cliente trabaja y qué garantiza que nunca vea datos de otro.

## Requirements

### Requirement: Identidad de base sin privilegios
El portal SHALL conectarse a la base con una identidad que pertenezca solo al rol que le corresponde. La aplicación SHALL negarse a arrancar si alguna de sus identidades de base es `db_owner` o `sysadmin`, o si no pertenece al rol esperado.

#### Scenario: Identidades de dev correctas
- **WHEN** la aplicación arranca en dev con `dev_portal`, `dev_job` y `dev_admin` configurados
- **THEN** la comprobación de arranque pasa

#### Scenario: Conexión como dueño de la base
- **WHEN** la identidad del portal es `db_owner`
- **THEN** la comprobación falla con un mensaje que explica que esa identidad pasa por alto el RLS

#### Scenario: Intento de recuperar la identidad original
- **WHEN** una consulta del portal ejecuta `REVERT`
- **THEN** la conexión sigue con la identidad del portal

### Requirement: Cliente fijado en la conexión
Toda conexión del portal para un pedido SHALL llevar el usuario y el cliente en `SESSION_CONTEXT` como solo lectura. Una conexión sin cliente SHALL no ver datos de ningún cliente, y el cliente de una conexión SHALL no quedar activo en la siguiente.

#### Scenario: Sin cliente
- **WHEN** el portal consulta propiedades sin cliente en la sesión
- **THEN** no obtiene ninguna fila

#### Scenario: Con cliente
- **WHEN** el portal consulta propiedades con el Tenant A en la sesión
- **THEN** obtiene solo las del Tenant A

#### Scenario: Conexiones reutilizadas
- **WHEN** se abren seguidas una conexión del Tenant A, una sin cliente y una del Tenant B
- **THEN** cada una ve solo lo que le corresponde

#### Scenario: Cambio de cliente dentro de una conexión
- **WHEN** una consulta intenta cambiar `tenant_id` en la sesión
- **THEN** la base lo rechaza

### Requirement: Ingreso de desarrollo solo en Development
En el ambiente Development el portal SHALL permitir entrar eligiendo un usuario de prueba. Fuera de Development esa forma de ingreso SHALL no existir.

#### Scenario: Ingreso en Development
- **WHEN** se elige a Ana en la pantalla de ingreso
- **THEN** queda con sesión iniciada como Ana

#### Scenario: Ingreso fuera de Development
- **WHEN** el portal corre en Production y se envía el formulario de ingreso de desarrollo
- **THEN** no se inicia ninguna sesión y la pantalla de ingreso no lista usuarios

### Requirement: Elección de cliente verificada en el servidor
El cliente con el que trabaja un usuario SHALL resolverse en el servidor contra sus membresías activas. Un usuario con un solo cliente SHALL entrar directo; con varios, SHALL elegir.

#### Scenario: Un solo cliente
- **WHEN** Ana (solo Tenant A) inicia sesión
- **THEN** ve el inicio del Tenant A sin pasar por la elección de cliente

#### Scenario: Varios clientes
- **WHEN** Carla (Tenant A y Tenant B) inicia sesión
- **THEN** es enviada a elegir cliente y ve los dos

#### Scenario: Cliente ajeno
- **WHEN** Ana envía el formulario de elección con el número del Tenant B
- **THEN** el pedido es rechazado y sigue trabajando con el Tenant A

### Requirement: Membresía verificada en cada pedido
En cada pedido el portal SHALL comprobar que el usuario, el cliente y la membresía siguen activos. Si no, SHALL quitarle el acceso a ese cliente en ese mismo pedido.

#### Scenario: Membresía desactivada con la sesión abierta
- **GIVEN** Carla está trabajando con el Tenant B
- **WHEN** se desactiva su membresía en el Tenant B y hace otro pedido
- **THEN** es enviada a elegir cliente y el Tenant B ya no aparece

### Requirement: Aislamiento a través de las páginas
Ninguna página SHALL mostrar datos de un cliente distinto del elegido.

#### Scenario: Inicio de Ana
- **WHEN** Ana abre el inicio
- **THEN** ve el nombre del Tenant A y ningún dato del Tenant B

#### Scenario: Sin sesión
- **WHEN** se pide el inicio sin sesión
- **THEN** el portal redirige a la pantalla de ingreso

### Requirement: Solo lectura con la suscripción suspendida
Con la suscripción suspendida el portal SHALL mostrar un aviso fijo, SHALL seguir mostrando los datos y SHALL rechazar en el servidor cualquier escritura, salvo salir y cambiar de cliente.

#### Scenario: Cliente suspendido
- **GIVEN** la suscripción del Tenant B está suspendida
- **WHEN** Bruno abre el inicio
- **THEN** ve el aviso de suspensión y sus indicadores

#### Scenario: Escritura con el cliente suspendido
- **GIVEN** la suscripción del Tenant B está suspendida
- **WHEN** Bruno envía un formulario de una página del portal
- **THEN** el pedido no se procesa y es enviado a la página de solo lectura

#### Scenario: Salir con el cliente suspendido
- **GIVEN** la suscripción del Tenant B está suspendida
- **WHEN** Bruno elige salir
- **THEN** la sesión se cierra
