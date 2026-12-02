/*
  Filtro de ops.tenant_membership (design D4b): ademas del tenant de la sesion,
  deja ver las membresias del usuario de la sesion (SESSION_CONTEXT('user_id')),
  para que el servidor resuelva a que tenants pertenece antes de fijar uno.
*/
CREATE FUNCTION [security].[fn_membership_predicate] (@tenant_id INT, @user_account_id INT)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
    SELECT 1 AS [is_allowed]
    WHERE @tenant_id = CAST(SESSION_CONTEXT(N'tenant_id') AS INT)
       OR @user_account_id = CAST(SESSION_CONTEXT(N'user_id') AS INT)
       OR IS_MEMBER(N'platform_admin') = 1
       OR IS_MEMBER(N'powerbi_reader') = 1
       OR IS_MEMBER(N'db_owner') = 1;
GO
