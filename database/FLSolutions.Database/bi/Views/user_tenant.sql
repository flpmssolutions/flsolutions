/*
  Mapeo email -> tenant_id para el RLS de Power BI (filtro DAX con USERPRINCIPALNAME()).
  Es una vista, no una tabla: una membresia o un usuario desactivado desaparece solo.
*/
CREATE VIEW [bi].[user_tenant]
AS
SELECT
    ua.[email],
    m.[tenant_id]
FROM [ops].[user_account] AS ua
INNER JOIN [ops].[tenant_membership] AS m
    ON m.[user_account_id] = ua.[user_account_id]
WHERE ua.[status_code] = 'active'
  AND m.[status_code] = 'active';
GO
