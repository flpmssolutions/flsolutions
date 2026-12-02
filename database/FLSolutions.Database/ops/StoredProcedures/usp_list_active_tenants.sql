/*
  Lista los tenants activos para que el job nocturno los recorra de a uno (design D4).
  Corre como owner para poder ver todos los tenants, pero devuelve solo tenant_id:
  ningun dato de negocio.
*/
CREATE PROCEDURE [ops].[usp_list_active_tenants]
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;
    SELECT t.[tenant_id]
    FROM [ops].[tenant] AS t
    WHERE t.[status_code] = 'active'
    ORDER BY t.[tenant_id];
END;
GO
