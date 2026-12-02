/*
  Filtro de ops.user_account (sin tenant_id): la cuenta es visible si es el usuario
  de la sesion o si tiene membresia en el tenant de la sesion.
*/
CREATE FUNCTION [security].[fn_user_predicate] (@user_account_id INT)
RETURNS TABLE
WITH SCHEMABINDING
AS
RETURN
    SELECT 1 AS [is_allowed]
    WHERE @user_account_id = CAST(SESSION_CONTEXT(N'user_id') AS INT)
       OR EXISTS (
            SELECT 1
            FROM [ops].[tenant_membership] AS m
            WHERE m.[user_account_id] = @user_account_id
              AND m.[tenant_id] = CAST(SESSION_CONTEXT(N'tenant_id') AS INT)
          )
       OR IS_MEMBER(N'platform_admin') = 1
       OR IS_MEMBER(N'powerbi_reader') = 1
       OR IS_MEMBER(N'db_owner') = 1;
GO
