using Dapper;
using FLSolutions.Core.Data;
using FLSolutions.Core.Tenancy;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>
/// Ingreso de desarrollo: lista los usuarios de prueba para entrar como cualquiera de ellos sin contraseña.
/// Solo se registra en el ambiente Development (ver Program.cs); en prod no existe y el ingreso es Entra External ID.
/// </summary>
public interface IDevLoginDirectory
{
    Task<IReadOnlyList<UserIdentity>> ListAsync(CancellationToken ct = default);
}

public sealed class DevLoginDirectory(IDbSessionFactory sessions) : IDevLoginDirectory
{
    public async Task<IReadOnlyList<UserIdentity>> ListAsync(CancellationToken ct = default)
    {
        // Con la identidad de administración, porque el portal no puede ver usuarios sin un cliente en la sesión.
        await using var session = await sessions.OpenAdminAsync(ct);
        var users = await session.Connection.QueryAsync<UserIdentity>(new CommandDefinition(
            """
            SELECT user_account_id AS UserAccountId, email AS Email, ISNULL(display_name, email) AS DisplayName
            FROM ops.user_account
            WHERE status_code = 'active'
            ORDER BY email;
            """,
            cancellationToken: ct));
        return users.ToList();
    }
}
