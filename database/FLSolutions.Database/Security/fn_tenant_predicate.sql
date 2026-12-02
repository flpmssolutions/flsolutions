/*
  Predicado de RLS por tenant (design D4).
  Deja pasar la fila si:
    - su tenant_id coincide con SESSION_CONTEXT('tenant_id'), o
    - quien consulta es platform_admin (admin de plataforma, auditado), o
    - quien consulta es powerbi_reader (solo puede leer vistas de bi; el aislamiento lo hace el RLS de Power BI), o
    - quien consulta es db_owner (deploy, procedimientos EXECUTE AS OWNER; un db_owner igual puede desactivar las policies).
*/
CREATE FUNCTION [security].[fn_tenant_predicate] (@tenant_id INT)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
    SELECT 1 AS [is_allowed]
    WHERE @tenant_id = CAST(SESSION_CONTEXT(N'tenant_id') AS INT)
       OR IS_MEMBER(N'platform_admin') = 1
       OR IS_MEMBER(N'powerbi_reader') = 1
       OR IS_MEMBER(N'db_owner') = 1;
GO
