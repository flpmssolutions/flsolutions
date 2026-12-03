# platform-admin Specification

## Purpose

Define la administración interna que usa el equipo de FL para dar de alta clientes, manejar suscripciones y planes, ajustar la plataforma y consultar la auditoría, con acceso restringido y cada acción registrada.

## Requirements

### Requirement: Acceso restringido a la lista de administradores
Las pantallas de administración SHALL estar disponibles solo para usuarios con sesión cuyo email esté en la lista de administradores de la configuración. Cualquier otro usuario, incluido un administrador de un cliente, SHALL ser rechazado al abrirlas y al enviar sus formularios.

#### Scenario: Administrador de FL
- **GIVEN** `soporte@fl.test` está en la lista de administradores
- **WHEN** entra y abre la administración
- **THEN** ve la lista de clientes, aunque no sea miembro de ninguno

#### Scenario: Administradora de un cliente
- **WHEN** Ana (administradora del Tenant A) abre la administración o envía uno de sus formularios
- **THEN** es enviada a la página de falta de permiso y no cambia nada

#### Scenario: Lista vacía
- **WHEN** la configuración no tiene ningún email en la lista
- **THEN** nadie puede entrar a la administración

### Requirement: Identidad de administración auditada
Toda operación de la administración SHALL ejecutarse con la identidad de administración de plataforma, nunca con la del portal ni con la del dueño de la base, y SHALL registrar qué usuario la hizo.

#### Scenario: Cambio auditado con el usuario
- **WHEN** `soporte@fl.test` cambia la suscripción del Tenant B
- **THEN** el evento de auditoría tiene tipo de actor "administración de plataforma" y el usuario de `soporte@fl.test`

### Requirement: Lista de clientes
La administración SHALL listar todos los clientes con su estado de suscripción, plan, unidades activas, unidades contratadas y fecha de fin de la prueba.

#### Scenario: Dos clientes
- **WHEN** el administrador abre la lista
- **THEN** ve el Tenant A y el Tenant B con su estado y sus unidades activas sobre las contratadas

### Requirement: Alta de clientes con su primer administrador
El administrador SHALL poder crear un cliente con nombre, país, moneda base, Moneda 1 y Moneda 2, plan, estado inicial (en prueba con fecha de fin, o activa) y el email de su primer administrador. El cliente, su suscripción y la membresía del primer administrador SHALL crearse juntos o no crearse.

#### Scenario: Alta con email nuevo
- **WHEN** el administrador crea "Cabañas del Sur" en prueba hasta el 31/01/2027 con `duena@sur.test`
- **THEN** existen el cliente, su suscripción en prueba y una cuenta `duena@sur.test` invitada como administradora de ese cliente, y queda auditado

#### Scenario: Alta con email que ya existe
- **GIVEN** `carla@multi.test` ya es usuaria de otros clientes
- **WHEN** el administrador crea un cliente con ella como primera administradora
- **THEN** se usa su cuenta existente y se le agrega la membresía de administradora del cliente nuevo

#### Scenario: Datos inválidos
- **WHEN** el alta tiene un nombre vacío, un email inválido, Moneda 1 igual a Moneda 2 o un plan desactivado
- **THEN** no se crea nada y el mensaje explica qué corregir

#### Scenario: Nombre repetido
- **WHEN** el administrador crea un cliente con el nombre de otro existente
- **THEN** el alta se rechaza con un mensaje que lo explica

### Requirement: Cambios de suscripción
El administrador SHALL poder cambiar el estado (en prueba, activa, suspendida), el plan, las unidades contratadas, la fecha de fin de la prueba y una nota interna de la suscripción de cualquier cliente. Cada cambio SHALL quedar en la auditoría del cliente.

#### Scenario: Suspender
- **WHEN** el administrador suspende el Tenant B
- **THEN** el portal del Tenant B queda en solo lectura y la auditoría registra el paso de "activa" a "suspendida"

#### Scenario: Reactivar
- **WHEN** el administrador vuelve a activar el Tenant B
- **THEN** sus usuarios pueden volver a subir archivos y hacer cambios

#### Scenario: Unidades contratadas por debajo de las activas
- **GIVEN** el Tenant A tiene 3 unidades activas
- **WHEN** el administrador baja las contratadas a 2
- **THEN** el cambio se guarda, las unidades existentes no cambian y el cliente no puede agregar ni reactivar unidades hasta estar por debajo del tope

#### Scenario: Prueba sin fecha de fin
- **WHEN** el administrador deja una suscripción "en prueba" sin fecha de fin
- **THEN** el cambio se rechaza con un mensaje que pide la fecha

### Requirement: Planes
El administrador SHALL poder listar, crear y editar planes (código, nombre, tope de unidades y si está activo). Un plan desactivado SHALL no ofrecerse para clientes nuevos ni para cambios de plan, y las suscripciones que ya lo usan SHALL seguir igual. Ningún plan SHALL borrarse.

#### Scenario: Crear un plan
- **WHEN** el administrador crea el plan "Inicial" con código `inicial` y tope de 5 unidades
- **THEN** el plan aparece disponible en el alta de clientes

#### Scenario: Código repetido
- **WHEN** el administrador crea un plan con un código existente
- **THEN** se rechaza con un mensaje que lo explica

#### Scenario: Desactivar un plan en uso
- **WHEN** el administrador desactiva el plan de un cliente existente
- **THEN** el cliente conserva su plan y el plan deja de ofrecerse

#### Scenario: Cambio de plan auditado
- **WHEN** el administrador crea o edita un plan
- **THEN** queda un evento en la auditoría de plataforma con el usuario, la acción y los valores anterior y nuevo

### Requirement: Ajustes de la plataforma
El administrador SHALL poder cambiar los ajustes de la plataforma (URL del tablero de Power BI y umbrales de las alertas del inicio), con validación según el tipo de cada ajuste. El umbral de agregación de huéspedes SHALL mostrarse sin poder editarse. Cada cambio SHALL registrarse con el valor anterior, el nuevo, el usuario y la fecha.

#### Scenario: Cargar la URL del tablero
- **WHEN** el administrador guarda una URL `https://app.powerbi.com/...`
- **THEN** el botón "Ver mi tablero completo" del inicio de los clientes queda habilitado con esa URL y el historial registra el cambio

#### Scenario: Valor inválido
- **WHEN** el administrador guarda `-3` como días sin cargas o una URL que no es `https`
- **THEN** el cambio se rechaza y el valor anterior se conserva

#### Scenario: Umbral de privacidad
- **WHEN** el administrador abre los ajustes
- **THEN** ve el umbral de agregación de huéspedes sin un campo para cambiarlo, y un pedido de cambio enviado igual se rechaza

### Requirement: Consulta de auditoría
El administrador SHALL poder ver, para cada cliente, sus últimos eventos de auditoría (fecha, actor, acción, recurso y resultado), solo para leer. El historial de ajustes de la plataforma SHALL poder verse en la pantalla de ajustes.

#### Scenario: Auditoría de un cliente
- **WHEN** el administrador abre la auditoría del Tenant A
- **THEN** ve sus eventos más recientes primero, incluidos los cambios de suscripción, y ningún evento del Tenant B

### Requirement: Nada se borra desde la administración
La administración SHALL no ofrecer ninguna forma de borrar clientes, suscripciones, planes, membresías ni eventos de auditoría.

#### Scenario: Sin borrado
- **WHEN** se revisan las pantallas y los permisos del rol de administración
- **THEN** no hay acción de borrar y el rol no tiene permiso `DELETE` sobre esas tablas
