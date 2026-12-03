/*
  Post-deployment: se ejecuta en cada publish, despues de aplicar el esquema.
  Todo lo que se incluye aqui debe ser idempotente.
*/
IF N'$(DeployEnvironment)' NOT IN (N'dev', N'prod')
    THROW 50000, N'DeployEnvironment debe ser ''dev'' o ''prod''. Publicar con /v:DeployEnvironment=<valor>.', 1;
GO

:r .\Seed.Catalogs.sql

-- Identidades de la aplicacion para dev: el script se autoexcluye si DeployEnvironment no es 'dev'.
:r .\Seed.DevPrincipals.sql

-- Datos sinteticos: el script se autoexcluye si DeployEnvironment no es 'dev'.
:r .\Seed.DevData.sql

-- Cuenta sintetica del equipo de FL para /admin: el script se autoexcluye si DeployEnvironment no es 'dev'.
:r .\Seed.DevPlatformAdmin.sql
