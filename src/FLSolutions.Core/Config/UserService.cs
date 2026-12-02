using System.Data;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using FLSolutions.Core.Tenancy;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Config;

public sealed record MemberRow(int UserAccountId, string Email, string? DisplayName, string RoleCode, string StatusCode, bool HasLoggedIn)
{
    public bool IsActive => StatusCode == "active";
    public bool IsAdmin => RoleCode == TenantAccess.AdminRole;

    /// <summary>Invitado que todavía no entró nunca.</summary>
    public bool IsPending => IsActive && !HasLoggedIn;
}

public interface IUserService
{
    Task<IReadOnlyList<MemberRow>> ListAsync(TenantScope scope, CancellationToken ct = default);
    Task<OpResult<string>> InviteAsync(TenantScope scope, string? email, string? displayName, string? roleCode, CancellationToken ct = default);
    Task<OpResult> ChangeRoleAsync(TenantScope scope, int userAccountId, string? roleCode, CancellationToken ct = default);
    Task<OpResult> SetStatusAsync(TenantScope scope, int userAccountId, bool active, CancellationToken ct = default);
}

/// <summary>
/// Usuarios del cliente. Reglas: no se borran (se desactiva la membresía), no se puede dejar al cliente sin
/// ningún administrador activo, y cada alta, baja y cambio de rol queda en <c>ops.audit_event</c>.
/// </summary>
public sealed class UserService(IDbSessionFactory sessions) : IUserService
{
    private const string LastAdminMessage =
        "Es el único administrador activo de la cuenta. Nombrá a otro administrador antes de hacer este cambio, para que la cuenta no quede sin nadie que la pueda administrar.";

    public async Task<IReadOnlyList<MemberRow>> ListAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<MemberRow>(new CommandDefinition(
            """
            SELECT u.user_account_id AS UserAccountId, u.email AS Email, u.display_name AS DisplayName,
                   m.role_code AS RoleCode,
                   CASE WHEN u.status_code = 'active' THEN m.status_code ELSE 'inactive' END AS StatusCode,
                   CAST(CASE WHEN u.last_login_at_utc IS NULL THEN 0 ELSE 1 END AS BIT) AS HasLoggedIn
            FROM ops.tenant_membership AS m
            INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
            WHERE m.tenant_id = @tenantId
            ORDER BY CASE WHEN m.status_code = 'active' THEN 0 ELSE 1 END, u.email;
            """, new { tenantId = scope.TenantId }, cancellationToken: ct))).ToList();
    }

    public async Task<OpResult<string>> InviteAsync(TenantScope scope, string? email, string? displayName, string? roleCode, CancellationToken ct = default)
    {
        email = email?.Trim();
        if (string.IsNullOrEmpty(email) || email.Length > 320 || !System.Net.Mail.MailAddress.TryCreate(email, out var parsed) || parsed.Address != email)
            return OpResult<string>.Fail("Escribí un email válido.");
        if (!IsRole(roleCode)) return OpResult<string>.Fail("Elegí un rol.");
        if (displayName?.Trim().Length > 200) return OpResult<string>.Fail("El nombre es demasiado largo (máximo 200 caracteres).");

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var parameters = new DynamicParameters();
        parameters.Add("email", email);
        parameters.Add("display_name", displayName);
        parameters.Add("role_code", roleCode);
        parameters.Add("user_account_id", dbType: DbType.Int32, direction: ParameterDirection.Output);
        parameters.Add("outcome", dbType: DbType.AnsiString, size: 20, direction: ParameterDirection.Output);
        try
        {
            await session.Connection.ExecuteAsync(new CommandDefinition(
                "ops.usp_membership_invite", parameters, commandType: CommandType.StoredProcedure, cancellationToken: ct));
        }
        catch (SqlException)
        {
            return OpResult<string>.Fail("No pudimos enviar la invitación. Revisá el email y probá de nuevo.");
        }

        return parameters.Get<string?>("outcome") switch
        {
            "invited" => OpResult<string>.Success($"Invitamos a {email}. Va a poder entrar con ese email."),
            "reactivated" => OpResult<string>.Success($"{email} ya había estado en la cuenta: lo volvimos a habilitar."),
            "already_member" => OpResult<string>.Fail($"{email} ya es parte de la cuenta."),
            _ => OpResult<string>.Fail("No pudimos enviar la invitación. Probá de nuevo."),
        };
    }

    public Task<OpResult> ChangeRoleAsync(TenantScope scope, int userAccountId, string? roleCode, CancellationToken ct = default)
        => !IsRole(roleCode)
            ? Task.FromResult(OpResult.Fail("Elegí un rol."))
            : ChangeAsync(scope, userAccountId, current => current with { RoleCode = roleCode! }, "membership.role_changed", ct);

    public Task<OpResult> SetStatusAsync(TenantScope scope, int userAccountId, bool active, CancellationToken ct = default)
        => ChangeAsync(scope, userAccountId, current => current with { StatusCode = active ? "active" : "inactive" },
            active ? "membership.activated" : "membership.deactivated", ct);

    private async Task<OpResult> ChangeAsync(TenantScope scope, int userAccountId, Func<Membership, Membership> change, string action, CancellationToken ct)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        // Serializable + UPDLOCK: dos administradores que se degradan entre sí a la vez no pueden dejar la cuenta sin ninguno.
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(IsolationLevel.Serializable, ct);

        var members = (await db.QueryAsync<Membership>(new CommandDefinition(
            """
            SELECT m.user_account_id AS UserAccountId, m.role_code AS RoleCode, m.status_code AS StatusCode,
                   CAST(CASE WHEN u.status_code = 'active' THEN 1 ELSE 0 END AS BIT) AS AccountActive
            FROM ops.tenant_membership AS m WITH (UPDLOCK, HOLDLOCK)
            INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
            WHERE m.tenant_id = @tenantId;
            """, new { tenantId = scope.TenantId }, tx, cancellationToken: ct))).ToList();

        var current = members.FirstOrDefault(m => m.UserAccountId == userAccountId);
        if (current is null) return OpResult.Fail("Ese usuario no es parte de la cuenta.");

        var updated = change(current);
        if (updated == current) return OpResult.Success;

        var otherAdmins = members.Any(m => m.UserAccountId != userAccountId && m.IsActiveAdmin);
        if (current.IsActiveAdmin && !updated.IsActiveAdmin && !otherAdmins)
            return OpResult.Fail(LastAdminMessage);

        await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.tenant_membership
            SET role_code = @RoleCode, status_code = @StatusCode, updated_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId AND user_account_id = @UserAccountId;
            """, new { tenantId = scope.TenantId, updated.RoleCode, updated.StatusCode, updated.UserAccountId }, tx, cancellationToken: ct));
        await Audit.WriteAsync(db, tx, scope, action, "tenant_membership", userAccountId,
            new { from_role = current.RoleCode, to_role = updated.RoleCode, from_status = current.StatusCode, to_status = updated.StatusCode }, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    private static bool IsRole(string? roleCode) => roleCode is TenantAccess.AdminRole or TenantAccess.MemberRole;

    private sealed record Membership(int UserAccountId, string RoleCode, string StatusCode, bool AccountActive)
    {
        public bool IsActiveAdmin => RoleCode == TenantAccess.AdminRole && StatusCode == "active" && AccountActive;
    }
}
