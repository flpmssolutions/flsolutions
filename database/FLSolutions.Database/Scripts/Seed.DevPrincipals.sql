/*
  Identidades de la aplicacion para dev (portal-foundation, D2). Nunca corre fuera de DeployEnvironment = 'dev'.

  La instancia de dev usa solo autenticacion de Windows y quien desarrolla es sysadmin/db_owner, que
  pasa por alto el RLS. Para que el portal corra en dev con los mismos permisos que en prod, se conecta
  con Windows y cambia de identidad con EXECUTE AS USER a uno de estos usuarios sin login:
    - dev_portal -> app_portal
    - dev_job    -> app_job
    - dev_admin  -> platform_admin
  En prod no existen: cada pieza usa su identidad administrada, agregada al rol que corresponde.

  Idempotente. Va en su propio archivo porque Seed.DevData.sql se corta si los datos ya existen.
*/
IF N'$(DeployEnvironment)' = N'dev'
BEGIN
    IF USER_ID('dev_portal') IS NULL
    BEGIN
        CREATE USER [dev_portal] WITHOUT LOGIN;
        ALTER ROLE [app_portal] ADD MEMBER [dev_portal];
    END;

    IF USER_ID('dev_job') IS NULL
    BEGIN
        CREATE USER [dev_job] WITHOUT LOGIN;
        ALTER ROLE [app_job] ADD MEMBER [dev_job];
    END;

    IF USER_ID('dev_admin') IS NULL
    BEGIN
        CREATE USER [dev_admin] WITHOUT LOGIN;
        ALTER ROLE [platform_admin] ADD MEMBER [dev_admin];
    END;
END;
GO
