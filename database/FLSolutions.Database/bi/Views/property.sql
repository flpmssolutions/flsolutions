CREATE VIEW [bi].[property]
AS
SELECT
    p.[tenant_id],
    p.[property_id],
    p.[name] AS [property_name],
    p.[city],
    p.[country_code],
    p.[currency],
    p.[exclude_owner_block_from_availability]
FROM [ops].[property] AS p
WHERE p.[status_code] = 'active';
GO
