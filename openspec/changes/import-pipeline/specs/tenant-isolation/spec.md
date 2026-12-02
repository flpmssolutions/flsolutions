# Spec Delta

## MODIFIED Requirements

### Requirement: Datos sintéticos de dos tenants en dev
El despliegue en dev SHALL poder cargar un juego de datos sintéticos con dos tenants claramente distinguibles, y ese juego SHALL no desplegarse nunca en prod. Las reservas sintéticas SHALL cargarse a través del mismo proceso de validación e importación que usan los archivos de clientes, cubrir al menos los 12 meses anteriores y los 3 posteriores al día del deploy, e incluir al menos una fila rechazada por tenant, de modo que cada tenant quede con KPIs calculados y una carga con observaciones.

#### Scenario: Deploy en dev
- **WHEN** se publica el proyecto con el ambiente "dev"
- **THEN** existen dos tenants sintéticos con propiedades, unidades y reservas propias

#### Scenario: Deploy en prod
- **WHEN** se publica el proyecto con el ambiente "prod"
- **THEN** no se inserta ningún dato sintético

#### Scenario: Datos listos para el tablero
- **WHEN** termina el deploy en dev
- **THEN** cada tenant tiene KPIs diarios y mensuales para los 12 meses anteriores y los 3 posteriores, y al menos una carga "completada con observaciones"
