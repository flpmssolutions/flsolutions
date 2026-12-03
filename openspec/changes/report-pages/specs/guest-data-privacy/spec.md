# Spec Delta

## MODIFIED Requirements

### Requirement: Power BI sin datos individuales de huéspedes
Las vistas publicadas para Power BI SHALL exponer atributos de huéspedes solo agregados por tenant, propiedad y período, con dos niveles de período (mes y año), y SHALL omitir todo grupo con menos huéspedes que el umbral mínimo de agregación. En cada nivel, los grupos por debajo del umbral SHALL sumarse en un único grupo "Otros", que también SHALL omitirse si no alcanza el umbral.

#### Scenario: Grupo chico
- **GIVEN** un umbral mínimo de 5
- **WHEN** en un mes una propiedad tiene 2 reservas de huéspedes de Uruguay
- **THEN** la vista de Power BI no muestra a Uruguay en ese mes

#### Scenario: Grupos chicos sumados en Otros
- **GIVEN** un umbral mínimo de 5
- **WHEN** en un mes una propiedad tiene 10 reservas de Argentina, 3 de Brasil y 3 de Chile
- **THEN** la vista muestra para ese mes Argentina con 10 y "Otros" con 6, y no muestra Brasil ni Chile

#### Scenario: Otros por debajo del umbral
- **GIVEN** un umbral mínimo de 5
- **WHEN** en un mes los grupos por debajo del umbral suman 4 reservas
- **THEN** la vista no muestra "Otros" para ese mes

#### Scenario: Nivel anual con más detalle
- **GIVEN** un umbral mínimo de 5
- **WHEN** una propiedad tiene 3 reservas de Brasil en cada uno de dos meses del mismo año
- **THEN** la vista no muestra a Brasil en esos meses, pero sí en el año con 6

#### Scenario: Acceso directo al perfil
- **WHEN** el rol de Power BI intenta leer la tabla de perfiles de huésped
- **THEN** la operación falla por falta de permisos
