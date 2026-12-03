using System.Net.Mail;
using System.Text.Json;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Config;
using FLSolutions.Core.Data;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Admin;

public interface ITenantAdminService
{
    Task<IReadOnlyList<TenantRow>> ListAsync(AdminActor actor, CancellationToken ct = default);
    Task<TenantDetail?> GetAsync(AdminActor actor, int tenantId, CancellationToken ct = default);
    Task<IReadOnlyList<TenantAdminMember>> ListMembersAsync(AdminActor actor, int tenantId, CancellationToken ct = default);

    /// <summary>Crea el cliente, su suscripción y la membresía de su primer administrador, todo o nada (D5).</summary>
    Task<OpResult<int>> CreateAsync(AdminActor actor, NewTenantInput input, CancellationToken ct = default);

    /// <summary>Estado, plan, unidades contratadas, fin de la prueba y nota de la suscripción (D6).</summary>
    Task<OpResult> UpdateSubscriptionAsync(AdminActor actor, int tenantId, SubscriptionInput input, CancellationToken ct = default);
}

/// <summary>
/// Clientes y suscripciones desde la administración interna. Todo con la identidad <c>platform_admin</c> y el usuario de
/// FL en la sesión: los triggers de <c>ops.tenant</c> y <c>ops.subscription</c> auditan cada cambio con ese usuario.
/// </summary>
public sealed class TenantAdminService(IDbSessionFactory sessions) : ITenantAdminService
{
    public async Task<IReadOnlyList<TenantRow>> ListAsync(AdminActor actor, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return (await session.Connection.QueryAsync<TenantRow>(new CommandDefinition(
            """
            SELECT t.tenant_id AS TenantId, t.name AS Name, t.country_code AS CountryCode, t.base_currency AS BaseCurrency,
                   t.created_at_utc AS CreatedAtUtc, s.status_code AS SubscriptionStatus, st.name AS SubscriptionStatusName,
                   p.name AS PlanName,
                   (SELECT COUNT(*) FROM ops.unit AS u WHERE u.tenant_id = t.tenant_id AND u.status_code = 'active') AS ActiveUnits,
                   s.contracted_units AS ContractedUnits, p.max_units AS PlanMaxUnits, CAST(s.trial_ends_on AS DATETIME2) AS TrialEndsOn
            FROM ops.tenant AS t
            LEFT JOIN ops.subscription AS s ON s.tenant_id = t.tenant_id
            LEFT JOIN ops.subscription_status AS st ON st.status_code = s.status_code
            LEFT JOIN ops.subscription_plan AS p ON p.plan_id = s.plan_id
            ORDER BY t.name;
            """, cancellationToken: ct))).ToList();
    }

    public async Task<TenantDetail?> GetAsync(AdminActor actor, int tenantId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return await GetAsync(session.Connection, null, tenantId, ct);
    }

    private static Task<TenantDetail?> GetAsync(SqlConnection db, SqlTransaction? tx, int tenantId, CancellationToken ct)
        => db.QuerySingleOrDefaultAsync<TenantDetail>(new CommandDefinition(
            """
            SELECT t.tenant_id AS TenantId, t.name AS Name, t.country_code AS CountryCode, t.base_currency AS BaseCurrency,
                   t.report_currency_1 AS ReportCurrency1, t.report_currency_2 AS ReportCurrency2, t.created_at_utc AS CreatedAtUtc,
                   s.subscription_id AS SubscriptionId, s.status_code AS SubscriptionStatus, s.plan_id AS PlanId, p.name AS PlanName,
                   s.contracted_units AS ContractedUnits, p.max_units AS PlanMaxUnits, CAST(s.trial_ends_on AS DATETIME2) AS TrialEndsOn,
                   s.suspended_at_utc AS SuspendedAtUtc, s.notes AS Notes, CAST(s.started_on AS DATETIME2) AS StartedOn,
                   (SELECT COUNT(*) FROM ops.unit AS u WHERE u.tenant_id = t.tenant_id AND u.status_code = 'active') AS ActiveUnits
            FROM ops.tenant AS t
            LEFT JOIN ops.subscription AS s ON s.tenant_id = t.tenant_id
            LEFT JOIN ops.subscription_plan AS p ON p.plan_id = s.plan_id
            WHERE t.tenant_id = @tenantId;
            """, new { tenantId }, tx, cancellationToken: ct));

    public async Task<IReadOnlyList<TenantAdminMember>> ListMembersAsync(AdminActor actor, int tenantId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        return (await session.Connection.QueryAsync<TenantAdminMember>(new CommandDefinition(
            """
            SELECT u.email AS Email, u.display_name AS DisplayName, m.role_code AS RoleCode, m.status_code AS StatusCode,
                   u.last_login_at_utc AS LastLoginAtUtc
            FROM ops.tenant_membership AS m
            INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
            WHERE m.tenant_id = @tenantId
            ORDER BY CASE WHEN m.role_code = 'admin' THEN 0 ELSE 1 END, u.email;
            """, new { tenantId }, cancellationToken: ct))).ToList();
    }

    public async Task<OpResult<int>> CreateAsync(AdminActor actor, NewTenantInput input, CancellationToken ct = default)
    {
        var name = input.Name?.Trim();
        var email = input.AdminEmail?.Trim().ToLowerInvariant();
        var adminName = string.IsNullOrWhiteSpace(input.AdminName) ? null : input.AdminName.Trim();

        if (string.IsNullOrEmpty(name)) return OpResult<int>.Fail("Poné el nombre del cliente.");
        if (name.Length > 200) return OpResult<int>.Fail("El nombre puede tener hasta 200 caracteres.");
        if (!ConfigCatalog.IsCurrency(input.BaseCurrency)) return OpResult<int>.Fail("Elegí la moneda base de la lista.");
        if (!ConfigCatalog.IsCurrency(input.ReportCurrency1) || !ConfigCatalog.IsCurrency(input.ReportCurrency2))
            return OpResult<int>.Fail("Elegí la Moneda 1 y la Moneda 2 de la lista.");
        if (input.ReportCurrency1 == input.ReportCurrency2) return OpResult<int>.Fail("La Moneda 1 y la Moneda 2 tienen que ser distintas.");
        if (input.Status is not (SubscriptionStatuses.Trial or SubscriptionStatuses.Active))
            return OpResult<int>.Fail("Un cliente nuevo empieza en prueba o activo.");
        if (input.Status == SubscriptionStatuses.Trial && input.TrialEndsOn is null)
            return OpResult<int>.Fail("Indicá hasta cuándo dura la prueba.");
        if (input.ContractedUnits is <= 0 or > 10000) return OpResult<int>.Fail("Las unidades contratadas tienen que ser un número mayor que cero.");
        if (!IsEmail(email)) return OpResult<int>.Fail("El email del primer administrador no es válido.");
        if (adminName is { Length: > 200 }) return OpResult<int>.Fail("El nombre del administrador puede tener hasta 200 caracteres.");
        if (input.PlanId is null) return OpResult<int>.Fail("Elegí un plan.");
        if (!await IsCountryAsync(input.CountryCode, ct)) return OpResult<int>.Fail("Elegí el país de la lista.");

        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        var planActive = await db.ExecuteScalarAsync<bool?>(new CommandDefinition(
            "SELECT is_active FROM ops.subscription_plan WHERE plan_id = @planId;", new { planId = input.PlanId }, tx, cancellationToken: ct));
        if (planActive != true) return OpResult<int>.Fail("El plan elegido no existe o está desactivado.");

        var duplicated = await db.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT COUNT(*) FROM ops.tenant WITH (UPDLOCK, HOLDLOCK) WHERE name = @name;", new { name }, tx, cancellationToken: ct));
        if (duplicated > 0) return OpResult<int>.Fail("Ya hay un cliente con ese nombre.");

        var tenantId = await db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            INSERT INTO ops.tenant (name, country_code, base_currency, report_currency_1, report_currency_2)
            VALUES (@name, @country, @baseCurrency, @currency1, @currency2);
            SELECT CAST(SCOPE_IDENTITY() AS INT);
            """,
            new { name, country = input.CountryCode, baseCurrency = input.BaseCurrency, currency1 = input.ReportCurrency1, currency2 = input.ReportCurrency2 },
            tx, cancellationToken: ct));

        await db.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO ops.subscription (tenant_id, plan_id, status_code, contracted_units, started_on, trial_ends_on)
            VALUES (@tenantId, @planId, @status, @units, CAST(SYSUTCDATETIME() AS DATE), @trialEndsOn);
            """,
            new
            {
                tenantId, planId = input.PlanId, status = input.Status, units = input.ContractedUnits,
                trialEndsOn = input.Status == SubscriptionStatuses.Trial ? input.TrialEndsOn?.ToDateTime(TimeOnly.MinValue) : null,
            },
            tx, cancellationToken: ct));

        var account = await db.QuerySingleOrDefaultAsync<(int Id, string Status)?>(new CommandDefinition(
            "SELECT user_account_id, status_code FROM ops.user_account WHERE email = @email;", new { email }, tx, cancellationToken: ct));
        if (account is { Status: not "active" })
            return OpResult<int>.Fail("La cuenta de ese email está deshabilitada: usá otro email para el primer administrador.");

        var userId = account?.Id ?? await db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            INSERT INTO ops.user_account (email, display_name) VALUES (@email, @adminName);
            SELECT CAST(SCOPE_IDENTITY() AS INT);
            """, new { email, adminName }, tx, cancellationToken: ct));

        await db.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO ops.tenant_membership (tenant_id, user_account_id, role_code) VALUES (@tenantId, @userId, 'admin');
            INSERT INTO ops.audit_event (tenant_id, actor_kind, actor_user_account_id, action, resource_type, resource_id, details)
            VALUES (@tenantId, 'platform_admin', @actorId, 'membership.invited', 'tenant_membership', @resourceId, @details);
            """,
            new
            {
                tenantId, userId, actorId = actor.UserAccountId, resourceId = userId.ToString(),
                details = JsonSerializer.Serialize(new { role = "admin", new_account = account is null, origin = "admin.tenant_created" }),
            },
            tx, cancellationToken: ct));

        await tx.CommitAsync(ct);
        return OpResult<int>.Success(tenantId);
    }

    public async Task<OpResult> UpdateSubscriptionAsync(AdminActor actor, int tenantId, SubscriptionInput input, CancellationToken ct = default)
    {
        var notes = string.IsNullOrWhiteSpace(input.Notes) ? null : input.Notes.Trim();
        if (!SubscriptionStatuses.IsValid(input.Status)) return OpResult.Fail("Elegí un estado de la lista.");
        if (input.Status == SubscriptionStatuses.Trial && input.TrialEndsOn is null)
            return OpResult.Fail("Una suscripción en prueba necesita la fecha de fin de la prueba.");
        if (input.ContractedUnits is <= 0 or > 10000) return OpResult.Fail("Las unidades contratadas tienen que ser un número mayor que cero, o quedar vacías para usar el tope del plan.");
        if (notes is { Length: > 500 }) return OpResult.Fail("La nota puede tener hasta 500 caracteres.");
        if (input.PlanId is null) return OpResult.Fail("Elegí un plan.");

        await using var session = await sessions.OpenAdminAsync(actor.UserAccountId, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        var current = await GetAsync(db, tx, tenantId, ct);
        if (current is null) return OpResult.Fail("El cliente no existe.");
        if (current.SubscriptionId is null) return OpResult.Fail("El cliente no tiene suscripción.");

        // Un plan desactivado no se ofrece más, pero quien ya lo tiene lo conserva.
        var planActive = await db.ExecuteScalarAsync<bool?>(new CommandDefinition(
            "SELECT is_active FROM ops.subscription_plan WHERE plan_id = @planId;", new { planId = input.PlanId }, tx, cancellationToken: ct));
        if (planActive is null) return OpResult.Fail("El plan elegido no existe.");
        if (planActive == false && input.PlanId != current.PlanId) return OpResult.Fail("Ese plan está desactivado: elegí otro.");

        await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.subscription
            SET status_code = @status, plan_id = @planId, contracted_units = @units, trial_ends_on = @trialEndsOn, notes = @notes,
                suspended_at_utc = CASE WHEN @status = 'suspended' THEN COALESCE(suspended_at_utc, SYSUTCDATETIME()) END,
                updated_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId;
            """,
            new
            {
                tenantId, status = input.Status, planId = input.PlanId, units = input.ContractedUnits, notes,
                trialEndsOn = input.TrialEndsOn?.ToDateTime(TimeOnly.MinValue),
            },
            tx, cancellationToken: ct));

        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    private static bool IsEmail(string? email)
    {
        if (string.IsNullOrEmpty(email) || email.Length > 320 || email.Contains(' ')) return false;
        try { return new MailAddress(email).Address == email && email.Contains('.', StringComparison.Ordinal); }
        catch (FormatException) { return false; }
    }

    /// <summary>El catálogo de países es global; se lee con la identidad del portal, sin cliente.</summary>
    private async Task<bool> IsCountryAsync(string? code, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(code) || code.Length != 2) return false;
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        return await session.Connection.ExecuteScalarAsync<int>(new CommandDefinition(
            "SELECT COUNT(*) FROM analytics.country WHERE country_code = @code;", new { code }, cancellationToken: ct)) == 1;
    }
}
