/*
  Tenants con trabajo pendiente para el proceso en segundo plano (portal-uploads, D7):
  cargas esperando validacion o importacion, o pedidos de recalculo sin atender.

  Corre como owner para poder mirar todos los tenants, pero devuelve solo tenant_id: ningun dato
  de negocio. El proceso despues abre una conexion por tenant, con el RLS activo.
*/
CREATE PROCEDURE [ops].[usp_list_pending_work]
WITH EXECUTE AS OWNER
AS
BEGIN
    SET NOCOUNT ON;

    SELECT t.[tenant_id]
    FROM [ops].[tenant] AS t
    WHERE t.[status_code] = 'active'
      AND (
            EXISTS (SELECT 1 FROM [ops].[upload_batch] AS b
                    WHERE b.[tenant_id] = t.[tenant_id] AND (b.[status_code] = 'validating' OR b.[status_code] = 'ready_to_import'))
         OR EXISTS (SELECT 1 FROM [ops].[recalc_request] AS r
                    WHERE r.[tenant_id] = t.[tenant_id] AND r.[status_code] = 'pending')
          )
    ORDER BY t.[tenant_id];
END;
GO
