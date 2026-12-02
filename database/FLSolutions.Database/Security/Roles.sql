/*
  Roles de base de datos (design D5). Ninguno es db_owner ni tiene ALTER/CONTROL.
  Los usuarios concretos (identidades administradas en Azure, usuarios locales en dev)
  se crean por ambiente fuera del dacpac y se agregan a estos roles.
*/
CREATE ROLE [app_portal] AUTHORIZATION [dbo];
GO
CREATE ROLE [app_job] AUTHORIZATION [dbo];
GO
CREATE ROLE [powerbi_reader] AUTHORIZATION [dbo];
GO
CREATE ROLE [platform_admin] AUTHORIZATION [dbo];
GO
