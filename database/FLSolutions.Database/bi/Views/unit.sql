CREATE VIEW [bi].[unit]
AS
SELECT
    u.[tenant_id],
    u.[unit_id],
    u.[property_id],
    u.[name] AS [unit_name],
    ut.[name] AS [unit_type_name],
    u.[capacity]
FROM [ops].[unit] AS u
LEFT JOIN [ops].[unit_type] AS ut
    ON ut.[tenant_id] = u.[tenant_id]
   AND ut.[unit_type_id] = u.[unit_type_id]
WHERE u.[status_code] = 'active';
GO
