# guest-data-privacy Specification

## Purpose
Limita los datos de huéspedes que la plataforma guarda a los atributos mínimos con valor analítico y garantiza que ningún dato individual de huéspedes llegue a Power BI ni se pueda reidentificar desde los agregados.

## Requirements

### Requirement: Solo atributos mínimos del huésped
El perfil de huésped SHALL guardar, por reserva, únicamente país/nacionalidad, ciudad de origen, rango etario, cantidad de adultos y cantidad de menores. La base SHALL no tener columnas para nombre, documento, teléfono, email ni dirección de huéspedes en ninguna tabla, incluida la zona de espera.

#### Scenario: Esquema sin identificadores directos
- **WHEN** se inspecciona el esquema desplegado
- **THEN** ninguna tabla tiene columnas de nombre, documento, teléfono, email ni dirección de huésped

### Requirement: Perfil asociado a una reserva del mismo tenant
Cada perfil de huésped SHALL corresponder a una sola reserva del mismo tenant y todos sus atributos SHALL ser opcionales, porque no todas las fuentes los informan.

#### Scenario: Fuente sin datos de huésped
- **WHEN** se importa una reserva de una fuente que no trae nacionalidad ni edades
- **THEN** la reserva se guarda igual y su perfil, si existe, tiene esos atributos vacíos

### Requirement: Rango etario como categoría
La edad SHALL guardarse solo como un rango de un catálogo fijo, nunca como edad exacta ni fecha de nacimiento.

#### Scenario: Rango inválido
- **WHEN** se intenta guardar un rango etario que no está en el catálogo
- **THEN** la operación falla

### Requirement: Power BI sin datos individuales de huéspedes
Las vistas publicadas para Power BI SHALL exponer atributos de huéspedes solo agregados por tenant, propiedad y período, y SHALL omitir todo grupo con menos huéspedes que el umbral mínimo de agregación.

#### Scenario: Grupo chico
- **GIVEN** un umbral mínimo de 5
- **WHEN** en un mes una propiedad tiene 2 reservas de huéspedes de Uruguay
- **THEN** la vista de Power BI no muestra ese grupo

#### Scenario: Acceso directo al perfil
- **WHEN** el rol de Power BI intenta leer la tabla de perfiles de huésped
- **THEN** la operación falla por falta de permisos
