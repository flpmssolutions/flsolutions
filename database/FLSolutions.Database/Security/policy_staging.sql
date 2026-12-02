-- RLS del esquema staging (design D4).
CREATE SECURITY POLICY [security].[policy_staging]
    ADD FILTER PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [staging].[reservation],
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [staging].[reservation] AFTER INSERT,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [staging].[reservation] AFTER UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [staging].[reservation] BEFORE UPDATE,
    ADD BLOCK PREDICATE [security].[fn_tenant_predicate]([tenant_id]) ON [staging].[reservation] BEFORE DELETE
WITH (STATE = ON, SCHEMABINDING = ON);
GO
