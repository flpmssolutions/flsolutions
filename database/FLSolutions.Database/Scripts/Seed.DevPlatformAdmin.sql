/*
  Cuenta sintetica del equipo de FL para la administracion interna en dev (portal-admin, D2).
  Nunca corre fuera de DeployEnvironment = 'dev'. No es miembro de ningun cliente: entra a /admin porque
  su email esta en Admin:Emails (appsettings.Development.json).

  Idempotente. Va en su propio archivo porque Seed.DevData.sql se corta si los datos ya existen.
  Empieza con GO: Seed.DevData.sql es un solo lote sin GO final y su RETURN cortaria tambien este script.
*/
GO
IF N'$(DeployEnvironment)' = N'dev'
   AND NOT EXISTS (SELECT 1 FROM [ops].[user_account] WHERE [email] = N'soporte@fl.test')
BEGIN
    INSERT INTO [ops].[user_account] ([entra_object_id], [email], [display_name])
    VALUES (NEWID(), N'soporte@fl.test', N'Soporte FL');
END;
GO
