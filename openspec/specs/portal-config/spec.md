# portal-config Specification

## Purpose

Define cómo un cliente configura desde el portal sus propiedades, unidades, anuncios vinculados, usuarios y preferencias.

## Requirements

### Requirement: Configuración solo para administradores
Las pantallas de propiedades, unidades, anuncios y usuarios SHALL estar disponibles solo para el rol `admin` del cliente. Un `member` SHALL ser rechazado tanto al abrirlas como al enviar sus formularios.

#### Scenario: Miembro abre la configuración
- **WHEN** Carla (miembro del Tenant A) pide una página de configuración
- **THEN** es enviada a la página de falta de permiso

#### Scenario: Miembro envía el formulario de invitación
- **WHEN** Carla envía el formulario de invitar usuarios
- **THEN** no se crea ningún usuario

### Requirement: Propiedades del cliente
Un administrador SHALL poder crear, editar, desactivar y volver a activar propiedades de su cliente. El nombre SHALL ser único dentro del cliente. La zona horaria y la moneda SHALL elegirse de listas cerradas. Una propiedad de otro cliente SHALL no existir para él.

#### Scenario: Alta
- **WHEN** Ana crea una propiedad
- **THEN** la propiedad queda en el Tenant A, Bruno no la ve y queda un evento de auditoría

#### Scenario: Nombre repetido
- **WHEN** Ana crea una propiedad con el nombre de otra suya
- **THEN** el alta se rechaza con un mensaje que lo explica

#### Scenario: Propiedad ajena
- **WHEN** Ana intenta editar, desactivar o agregar una unidad a una propiedad del Tenant B
- **THEN** la operación falla y la propiedad no cambia

### Requirement: Moneda y zona horaria fijas con reservas
Cuando una propiedad tiene reservas, su moneda y su zona horaria SHALL no poder cambiarse desde el portal. El resto de sus datos SHALL seguir siendo editable.

#### Scenario: Cambio de moneda con reservas
- **WHEN** Ana cambia la moneda de una propiedad con reservas
- **THEN** el cambio se rechaza y la moneda queda igual

#### Scenario: Cambio de ciudad con reservas
- **WHEN** Ana cambia la ciudad de esa propiedad
- **THEN** el cambio se guarda

### Requirement: Unidades y unidades contratadas
Un administrador SHALL poder agregar, editar, desactivar y volver a activar unidades. Agregar o reactivar una unidad SHALL rechazarse cuando el cliente ya tiene en uso todas las unidades contratadas. Las unidades existentes SHALL no verse afectadas por el tope.

#### Scenario: Tope alcanzado
- **GIVEN** el Tenant A tiene 3 unidades activas y 3 contratadas
- **WHEN** Ana agrega una unidad
- **THEN** el alta se rechaza con un mensaje que nombra el tope

#### Scenario: Desactivar libera un lugar
- **WHEN** Ana desactiva una unidad y agrega otra
- **THEN** el alta se acepta, y reactivar la primera se rechaza por el tope

#### Scenario: Unidad ajena
- **WHEN** Ana intenta renombrar o desactivar una unidad del Tenant B
- **THEN** la operación falla y la unidad no cambia

### Requirement: Nada se borra
El portal SHALL desactivar en lugar de borrar. Una unidad desactivada SHALL conservar sus reservas.

#### Scenario: Unidad desactivada
- **WHEN** Ana desactiva una unidad con reservas
- **THEN** las reservas de esa unidad siguen existiendo

### Requirement: Pedido de recálculo
Todo cambio que altera los indicadores (alta o cambio de estado de una unidad, cambio de estado de una propiedad, cambio de la política de ocupación) SHALL dejar un pedido de recálculo pendiente para el proceso en segundo plano, en el tenant del usuario.

#### Scenario: Política de ocupación
- **WHEN** Ana cambia la política de bloqueos del propietario de una propiedad
- **THEN** queda un pedido de recálculo pendiente para esa propiedad

#### Scenario: Pedido en otro tenant
- **WHEN** el portal intenta dejar un pedido de recálculo en otro tenant
- **THEN** la base lo rechaza

### Requirement: Anuncios vinculados
Un administrador SHALL poder indicar a qué unidad corresponde el título de un anuncio de un canal. Si ese anuncio ya estaba vinculado, SHALL pasar a la unidad elegida.

#### Scenario: Vínculo nuevo y movido
- **WHEN** Ana vincula un anuncio a la Cabaña 3 y después a la Cabaña 1
- **THEN** el anuncio queda una sola vez, vinculado a la Cabaña 1

#### Scenario: Unidad ajena
- **WHEN** Ana vincula un anuncio a una unidad del Tenant B
- **THEN** la operación falla y no se crea el vínculo

### Requirement: Invitación de usuarios
Un administrador SHALL poder invitar a una persona por email con un rol. La persona SHALL figurar como pendiente hasta su primer ingreso. Si el email ya tiene cuenta en otro cliente, SHALL reutilizarse sin tocar sus otras membresías. Si ya era miembro inactivo, SHALL reactivarse. La invitación SHALL quedar auditada.

#### Scenario: Email nuevo
- **WHEN** Ana invita a un email que no existe
- **THEN** se crea la cuenta sin identidad de Entra, queda como miembro del Tenant A en estado pendiente y Bruno no la ve

#### Scenario: Email de otro cliente
- **WHEN** Ana invita el email de un usuario del Tenant B
- **THEN** ese usuario pasa a ser miembro también del Tenant A y conserva su rol en el Tenant B

#### Scenario: Ya es miembro
- **WHEN** Ana invita a alguien que ya es miembro activo
- **THEN** no se duplica nada y se le informa

#### Scenario: Quien invita no es administrador del cliente
- **WHEN** un miembro, o un administrador de otro cliente, ejecuta la invitación
- **THEN** la base la rechaza y no se crea ninguna cuenta

### Requirement: Siempre queda un administrador
El portal SHALL rechazar cualquier cambio de rol o de estado que deje al cliente sin ningún administrador activo. Los cambios de rol y de estado SHALL quedar auditados.

#### Scenario: Único administrador
- **WHEN** Ana, única administradora, intenta pasar a miembro o deshabilitarse
- **THEN** el cambio se rechaza con un mensaje que lo explica

#### Scenario: Con otro administrador
- **GIVEN** Carla fue nombrada administradora
- **WHEN** Ana pasa a miembro
- **THEN** el cambio se acepta y queda auditado

#### Scenario: Administrador deshabilitado
- **GIVEN** Carla es administradora pero está deshabilitada
- **WHEN** Ana intenta pasar a miembro
- **THEN** el cambio se rechaza

### Requirement: Deshabilitar corta el acceso
Deshabilitar a un usuario en un cliente SHALL quitarle el acceso a ese cliente en el portal y en el RLS de Power BI, sin afectar sus otros clientes.

#### Scenario: Carla deshabilitada en el Tenant A
- **WHEN** Ana deshabilita a Carla
- **THEN** Carla no tiene acceso al Tenant A, no figura en `bi.user_tenant` para el Tenant A y sigue figurando para el Tenant B

### Requirement: Preferencias
Cada usuario SHALL poder elegir la frecuencia de su resumen por mail (semanal, mensual o ninguno), por cliente. Solo un administrador SHALL poder cambiar la Moneda 1 y la Moneda 2 del cliente, que SHALL ser distintas y de la lista.

#### Scenario: Frecuencia por cliente
- **WHEN** Carla elige "mensual" en el Tenant A
- **THEN** su preferencia en el Tenant B no cambia

#### Scenario: Monedas iguales
- **WHEN** Ana elige la misma moneda como Moneda 1 y Moneda 2
- **THEN** el cambio se rechaza

#### Scenario: Miembro cambia las monedas
- **WHEN** Carla envía el formulario de monedas
- **THEN** el pedido es rechazado y las monedas no cambian

### Requirement: Solo lectura en la configuración
Con la suscripción suspendida, los formularios de configuración SHALL ser rechazados y las pantallas SHALL seguir mostrando los datos.

#### Scenario: Alta de unidad con el cliente suspendido
- **GIVEN** la suscripción del Tenant B está suspendida
- **WHEN** Bruno envía el formulario de agregar una unidad
- **THEN** la unidad no se crea y Bruno sigue viendo sus propiedades
