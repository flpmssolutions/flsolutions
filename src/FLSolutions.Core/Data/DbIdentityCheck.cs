using Dapper;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;

namespace FLSolutions.Core.Data;

/// <summary>
/// Al arrancar, comprueba que cada identidad de base sea la del rol que le toca y que ninguna sea
/// <c>db_owner</c> ni <c>sysadmin</c>: esas dos pasan por alto el RLS y mostrarían datos de todos los clientes.
/// Si la comprobación falla, la aplicación no arranca.
/// </summary>
public sealed class DbIdentityCheck(IDbSessionFactory sessions, ILogger<DbIdentityCheck> logger) : IHostedService
{
    private static readonly (DbRole Role, string SqlRole)[] Expected =
    [
        (DbRole.Portal, "app_portal"),
        (DbRole.Job, "app_job"),
        (DbRole.Admin, "platform_admin"),
    ];

    public async Task StartAsync(CancellationToken cancellationToken)
    {
        foreach (var (role, sqlRole) in Expected)
            await VerifyAsync(sessions, role, sqlRole, cancellationToken);
        logger.LogInformation("Identidades de base verificadas: ninguna pasa por alto el RLS.");
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;

    public static async Task VerifyAsync(IDbSessionFactory sessions, DbRole role, string sqlRole, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(role, null, null, ct);
        var row = await session.Connection.QuerySingleAsync<(string UserName, int? IsOwner, int? IsSysadmin, int? InRole)>(
            new CommandDefinition(
                "SELECT USER_NAME(), IS_MEMBER('db_owner'), IS_SRVROLEMEMBER('sysadmin'), IS_MEMBER(@sqlRole);",
                new { sqlRole }, cancellationToken: ct));

        if (row.IsOwner == 1 || row.IsSysadmin == 1)
            throw new InvalidOperationException(
                $"La identidad de base '{row.UserName}' configurada para {role} es db_owner o sysadmin y pasa por alto el RLS. " +
                $"En dev, configurá Database:{role}:ExecuteAsUser; en prod, usá una identidad que solo esté en el rol {sqlRole}.");
        if (row.InRole != 1)
            throw new InvalidOperationException(
                $"La identidad de base '{row.UserName}' configurada para {role} no pertenece al rol {sqlRole}.");
    }
}
