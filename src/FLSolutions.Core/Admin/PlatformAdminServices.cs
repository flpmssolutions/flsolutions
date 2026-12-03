using System.Text.RegularExpressions;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Admin;

public interface IPlanAdminService
{
    Task<IReadOnlyList<PlanRow>> ListAsync(AdminActor actor, CancellationToken ct = default);
    Task<OpResult<int>> CreateAsync(AdminActor actor, PlanInput input, CancellationToken ct = default);

    /// <summary>Nombre, tope de unidades y activo. El código no cambia después de creado.</summary>
    Task<OpResult> UpdateAsync(AdminActor actor, int planId, PlanInput input, CancellationToken ct = default);
}

public interface ISettingsAdminService
{
    Task<IReadOnlyList<(SettingDefinition Definition, string Value, string? Description, DateTime UpdatedAtUtc)>> ListAsync(AdminActor actor, CancellationToken ct = default);
    Task<OpResult> UpdateAsync(AdminActor actor, string key, string? value, CancellationToken ct = default);
}

public interface IAuditQueryService
{
    Task<IReadOnlyList<AuditRow>> ListTenantAsync(AdminActor actor, int tenantId, int top = 200, CancellationToken ct = default);
    Task<IReadOnlyList<PlatformAuditRow>> ListPlatformAsync(AdminActor actor, string? resourceType = null, int top = 200, CancellationToken ct = default);
}

/// <summary>Planes comerciales (D7). Cada alta o cambio queda en la auditoría de plataforma, en la misma transacción.</summary>
public sealed partial class PlanAdminService(IDbSessionFactory sessions) : IPlanAdminService
{
    public async Task<IReadOnlyList<PlanRow>> ListAsync(AdminActor actor, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return (await session.Connection.QueryAsync<PlanRow>(new CommandDefinition(
            """
            SELECT p.plan_id AS PlanId, p.plan_code AS PlanCode, p.name AS Name, p.max_units AS MaxUnits, p.is_active AS IsActive,
                   (SELECT COUNT(*) FROM ops.subscription AS s WHERE s.plan_id = p.plan_id) AS Subscriptions
            FROM ops.subscription_plan AS p
            ORDER BY p.is_active DESC, p.name;
            """, cancellationToken: ct))).ToList();
    }

    public async Task<OpResult<int>> CreateAsync(AdminActor actor, PlanInput input, CancellationToken ct = default)
    {
        var code = input.PlanCode?.Trim().ToLowerInvariant();
        if (code is null || !PlanCode().IsMatch(code))
            return OpResult<int>.Fail("El código va en minúsculas, sin espacios: letras, números y guiones (de 2 a 30).");
        if (Validate(input) is { } error) return OpResult<int>.Fail(error);

        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        int planId;
        try
        {
            planId = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                """
                INSERT INTO ops.subscription_plan (plan_code, name, max_units, is_active) VALUES (@code, @name, @maxUnits, @isActive);
                SELECT CAST(SCOPE_IDENTITY() AS INT);
                """, new { code, name = input.Name!.Trim(), maxUnits = input.MaxUnits, isActive = input.IsActive }, tx, cancellationToken: ct));
        }
        catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
        {
            return OpResult<int>.Fail("Ya hay un plan con ese código.");
        }

        await PlatformAudit.WriteAsync(db, tx, actor, "plan.created", "subscription_plan", planId,
            new { to = new { plan_code = code, name = input.Name!.Trim(), max_units = input.MaxUnits, is_active = input.IsActive } }, ct);
        await tx.CommitAsync(ct);
        return OpResult<int>.Success(planId);
    }

    public async Task<OpResult> UpdateAsync(AdminActor actor, int planId, PlanInput input, CancellationToken ct = default)
    {
        if (Validate(input) is { } error) return OpResult.Fail(error);

        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        var before = await db.QuerySingleOrDefaultAsync<(string Name, int? MaxUnits, bool IsActive)?>(new CommandDefinition(
            "SELECT name, max_units, is_active FROM ops.subscription_plan WITH (UPDLOCK) WHERE plan_id = @planId;",
            new { planId }, tx, cancellationToken: ct));
        if (before is null) return OpResult.Fail("El plan no existe.");

        await db.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.subscription_plan SET name = @name, max_units = @maxUnits, is_active = @isActive WHERE plan_id = @planId;",
            new { planId, name = input.Name!.Trim(), maxUnits = input.MaxUnits, isActive = input.IsActive }, tx, cancellationToken: ct));

        await PlatformAudit.WriteAsync(db, tx, actor, "plan.updated", "subscription_plan", planId,
            new
            {
                from = new { name = before.Value.Name, max_units = before.Value.MaxUnits, is_active = before.Value.IsActive },
                to = new { name = input.Name!.Trim(), max_units = input.MaxUnits, is_active = input.IsActive },
            }, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    private static string? Validate(PlanInput input)
    {
        if (string.IsNullOrWhiteSpace(input.Name)) return "Poné el nombre del plan.";
        if (input.Name.Trim().Length > 100) return "El nombre puede tener hasta 100 caracteres.";
        if (input.MaxUnits is <= 0 or > 10000) return "El tope de unidades tiene que ser mayor que cero, o quedar vacío (sin tope).";
        return null;
    }

    [GeneratedRegex("^[a-z0-9][a-z0-9-]{1,29}$")]
    private static partial Regex PlanCode();
}

/// <summary>Ajustes de la plataforma (D8): solo las claves editables del catálogo, con validación y auditoría.</summary>
public sealed class SettingsAdminService(IDbSessionFactory sessions) : ISettingsAdminService
{
    public async Task<IReadOnlyList<(SettingDefinition Definition, string Value, string? Description, DateTime UpdatedAtUtc)>> ListAsync(
        AdminActor actor, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var rows = (await session.Connection.QueryAsync<(string Key, string Value, string? Description, DateTime UpdatedAtUtc)>(new CommandDefinition(
            "SELECT setting_key, setting_value, description, updated_at_utc FROM ops.platform_setting;", cancellationToken: ct)))
            .ToDictionary(r => r.Key);

        return PlatformSettingCatalog.All
            .Where(d => rows.ContainsKey(d.Key))
            .Select(d => (d, rows[d.Key].Value, rows[d.Key].Description, rows[d.Key].UpdatedAtUtc))
            .ToList();
    }

    public async Task<OpResult> UpdateAsync(AdminActor actor, string key, string? value, CancellationToken ct = default)
    {
        var definition = PlatformSettingCatalog.Get(key);
        if (definition is null) return OpResult.Fail("Ese ajuste no se puede cambiar desde acá.");
        if (!definition.Editable)
            return OpResult.Fail("Este ajuste no se cambia desde la administración: es el umbral de privacidad de los huéspedes y la decisión vigente es no bajarlo.");

        var (normalized, error) = PlatformSettingCatalog.Validate(definition, value);
        if (error is not null) return OpResult.Fail(error);

        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        var before = await db.ExecuteScalarAsync<string?>(new CommandDefinition(
            "SELECT setting_value FROM ops.platform_setting WITH (UPDLOCK) WHERE setting_key = @key;", new { key }, tx, cancellationToken: ct));
        if (before is null) return OpResult.Fail("El ajuste no existe en la base.");
        if (before == normalized) return OpResult.Success;

        await db.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.platform_setting SET setting_value = @normalized, updated_at_utc = SYSUTCDATETIME() WHERE setting_key = @key;",
            new { key, normalized }, tx, cancellationToken: ct));
        await PlatformAudit.WriteAsync(db, tx, actor, "setting.updated", "platform_setting", key, new { from = before, to = normalized }, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }
}

/// <summary>Consulta de auditoría (D9), solo lectura.</summary>
public sealed class AuditQueryService(IDbSessionFactory sessions) : IAuditQueryService
{
    public async Task<IReadOnlyList<AuditRow>> ListTenantAsync(AdminActor actor, int tenantId, int top = 200, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return (await session.Connection.QueryAsync<AuditRow>(new CommandDefinition(
            """
            SELECT TOP (@top) e.occurred_at_utc AS OccurredAtUtc, e.actor_kind AS ActorKind, u.email AS ActorEmail, e.actor_login AS ActorLogin,
                   e.action AS Action, e.resource_type AS ResourceType, e.resource_id AS ResourceId, e.result AS Result, e.details AS Details
            FROM ops.audit_event AS e
            LEFT JOIN ops.user_account AS u ON u.user_account_id = e.actor_user_account_id
            WHERE e.tenant_id = @tenantId
            ORDER BY e.occurred_at_utc DESC, e.audit_event_id DESC;
            """, new { tenantId, top }, cancellationToken: ct))).ToList();
    }

    public async Task<IReadOnlyList<PlatformAuditRow>> ListPlatformAsync(AdminActor actor, string? resourceType = null, int top = 200, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return (await session.Connection.QueryAsync<PlatformAuditRow>(new CommandDefinition(
            """
            SELECT TOP (@top) e.occurred_at_utc AS OccurredAtUtc, u.email AS ActorEmail, e.actor_login AS ActorLogin, e.action AS Action,
                   e.resource_type AS ResourceType, e.resource_id AS ResourceId, e.details AS Details
            FROM ops.platform_audit_event AS e
            LEFT JOIN ops.user_account AS u ON u.user_account_id = e.actor_user_account_id
            WHERE @resourceType IS NULL OR e.resource_type = @resourceType
            ORDER BY e.occurred_at_utc DESC, e.platform_audit_event_id DESC;
            """, new { resourceType, top }, cancellationToken: ct))).ToList();
    }
}
