using Dapper;
using FLSolutions.Core.Data;

namespace FLSolutions.Core.Tenancy;

public interface ITenantAccessService
{
    /// <summary>Clientes a los que el usuario puede entrar hoy (membresía, usuario y cliente activos).</summary>
    Task<IReadOnlyList<TenantAccess>> ListForUserAsync(int userAccountId, CancellationToken ct = default);

    /// <summary>Acceso del usuario a un cliente, o <c>null</c> si no tiene una membresía activa en él.</summary>
    Task<TenantAccess?> GetAsync(int userAccountId, int tenantId, CancellationToken ct = default);

    /// <summary>Anota el ingreso. Un invitado deja de figurar como "pendiente" a partir de acá.</summary>
    Task RecordLoginAsync(int userAccountId, CancellationToken ct = default);
}

public sealed class TenantAccessService(IDbSessionFactory sessions) : ITenantAccessService
{
    public async Task<IReadOnlyList<TenantAccess>> ListForUserAsync(int userAccountId, CancellationToken ct = default)
    {
        // Con solo el usuario en la sesión, el RLS deja ver sus propias membresías y nada más.
        IEnumerable<int> tenantIds;
        await using (var session = await sessions.OpenAsync(DbRole.Portal, userAccountId, null, ct))
        {
            tenantIds = await session.Connection.QueryAsync<int>(new CommandDefinition(
                """
                SELECT m.tenant_id
                FROM ops.tenant_membership AS m
                WHERE m.user_account_id = @userAccountId AND m.status_code = 'active'
                ORDER BY m.tenant_id;
                """,
                new { userAccountId }, cancellationToken: ct));
        }

        // El nombre del cliente solo se ve con ese cliente en la sesión: una conexión por cada uno.
        var result = new List<TenantAccess>();
        foreach (var tenantId in tenantIds)
        {
            var access = await GetAsync(userAccountId, tenantId, ct);
            if (access is not null)
                result.Add(access);
        }

        return result.OrderBy(a => a.TenantName, StringComparer.CurrentCultureIgnoreCase).ToList();
    }

    public async Task RecordLoginAsync(int userAccountId, CancellationToken ct = default)
    {
        // Con solo el usuario en la sesión, el RLS deja modificar únicamente su propia cuenta.
        await using var session = await sessions.OpenAsync(DbRole.Portal, userAccountId, null, ct);
        await session.Connection.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.user_account SET last_login_at_utc = SYSUTCDATETIME() WHERE user_account_id = @userAccountId;",
            new { userAccountId }, cancellationToken: ct));
    }

    public async Task<TenantAccess?> GetAsync(int userAccountId, int tenantId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, userAccountId, tenantId, ct);
        return await session.Connection.QuerySingleOrDefaultAsync<TenantAccess>(new CommandDefinition(
            """
            SELECT t.tenant_id AS TenantId, t.name AS TenantName, m.role_code AS RoleCode,
                   s.status_code AS SubscriptionStatus,
                   t.report_currency_1 AS ReportCurrency1, t.report_currency_2 AS ReportCurrency2,
                   s.contracted_units AS ContractedUnits
            FROM ops.tenant_membership AS m
            INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
            INNER JOIN ops.tenant AS t ON t.tenant_id = m.tenant_id
            LEFT JOIN ops.subscription AS s ON s.tenant_id = t.tenant_id
            WHERE m.user_account_id = @userAccountId
              AND m.tenant_id = @tenantId
              AND m.status_code = 'active'
              AND u.status_code = 'active'
              AND t.status_code = 'active';
            """,
            new { userAccountId, tenantId }, cancellationToken: ct));
    }
}
