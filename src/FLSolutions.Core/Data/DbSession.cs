using System.Data;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Options;

namespace FLSolutions.Core.Data;

/// <summary>
/// Conexión abierta con la identidad de un rol y, si corresponde, con el usuario y el tenant fijados en
/// <c>SESSION_CONTEXT</c>. El RLS de la base filtra por esos valores: nada de lo que se consulte por acá
/// puede ver datos de otro cliente.
/// </summary>
public sealed class DbSession : IAsyncDisposable
{
    private readonly byte[]? _revertCookie;

    internal DbSession(SqlConnection connection, byte[]? revertCookie)
    {
        Connection = connection;
        _revertCookie = revertCookie;
    }

    public SqlConnection Connection { get; }

    public async ValueTask DisposeAsync()
    {
        // Una conexión que vuelve al pool todavía impersonada falla al reutilizarse: hay que revertir antes.
        if (_revertCookie is not null && Connection.State == ConnectionState.Open)
        {
            try
            {
                await using var cmd = Connection.CreateCommand();
                cmd.CommandText = "REVERT WITH COOKIE = @cookie;";
                cmd.Parameters.Add("@cookie", SqlDbType.VarBinary, 8000).Value = _revertCookie;
                await cmd.ExecuteNonQueryAsync();
            }
            catch (SqlException)
            {
                SqlConnection.ClearPool(Connection);
            }
        }

        await Connection.DisposeAsync();
    }
}

public interface IDbSessionFactory
{
    /// <summary>
    /// Abre una conexión con la identidad del rol. <paramref name="userAccountId"/> y <paramref name="tenantId"/>
    /// se fijan como solo lectura en <c>SESSION_CONTEXT</c>: no se pueden cambiar mientras dure la conexión.
    /// </summary>
    Task<DbSession> OpenAsync(DbRole role, int? userAccountId, int? tenantId, CancellationToken ct = default);
}

public static class DbSessionFactoryExtensions
{
    /// <summary>Conexión del portal para un usuario dentro de un cliente ya verificado.</summary>
    public static Task<DbSession> OpenTenantAsync(this IDbSessionFactory factory, Tenancy.TenantScope scope, CancellationToken ct = default)
        => factory.OpenAsync(DbRole.Portal, scope.UserAccountId, scope.TenantId, ct);

    /// <summary>Conexión del proceso de cargas para un cliente (un tenant por vez, el RLS nunca se apaga).</summary>
    public static Task<DbSession> OpenJobAsync(this IDbSessionFactory factory, int tenantId, CancellationToken ct = default)
        => factory.OpenAsync(DbRole.Job, null, tenantId, ct);

    /// <summary>Conexión de administración interna: ve todos los clientes. Cada acción debe auditarse.</summary>
    public static Task<DbSession> OpenAdminAsync(this IDbSessionFactory factory, CancellationToken ct = default)
        => factory.OpenAsync(DbRole.Admin, null, null, ct);

    /// <summary>
    /// Conexión de administración interna con el usuario de FL en la sesión (sin cliente): los triggers de auditoría
    /// registran quién hizo cada cambio.
    /// </summary>
    public static Task<DbSession> OpenAdminAsync(this IDbSessionFactory factory, int userAccountId, CancellationToken ct = default)
        => factory.OpenAsync(DbRole.Admin, userAccountId, null, ct);
}

public sealed class DbSessionFactory(IOptions<DatabaseOptions> options) : IDbSessionFactory
{
    private readonly DatabaseOptions _options = options.Value;

    public async Task<DbSession> OpenAsync(DbRole role, int? userAccountId, int? tenantId, CancellationToken ct = default)
    {
        var identity = _options.For(role);
        identity.Validate(role);

        var connection = new SqlConnection(identity.ConnectionString);
        try
        {
            await connection.OpenAsync(ct);

            if (userAccountId is not null)
                await SetContextAsync(connection, "user_id", userAccountId.Value, ct);
            if (tenantId is not null)
                await SetContextAsync(connection, "tenant_id", tenantId.Value, ct);

            byte[]? cookie = null;
            if (!string.IsNullOrEmpty(identity.ExecuteAsUser))
                cookie = await ImpersonateAsync(connection, identity.ExecuteAsUser, ct);

            return new DbSession(connection, cookie);
        }
        catch
        {
            await connection.DisposeAsync();
            throw;
        }
    }

    private static async Task SetContextAsync(SqlConnection connection, string key, int value, CancellationToken ct)
    {
        await using var cmd = connection.CreateCommand();
        cmd.CommandType = CommandType.StoredProcedure;
        cmd.CommandText = "sys.sp_set_session_context";
        cmd.Parameters.Add("@key", SqlDbType.NVarChar, 128).Value = key;
        cmd.Parameters.Add("@value", SqlDbType.Int).Value = value;
        cmd.Parameters.Add("@read_only", SqlDbType.Bit).Value = true;
        await cmd.ExecuteNonQueryAsync(ct);
    }

    private static async Task<byte[]> ImpersonateAsync(SqlConnection connection, string userName, CancellationToken ct)
    {
        // Tiene que ir como lote sin parámetros: dentro de sp_executesql el EXECUTE AS se revierte al
        // terminar el lote. El nombre ya fue validado (solo letras, números y guion bajo).
        // El cookie impide que un REVERT suelto devuelva la conexión a la identidad de Windows.
        await using var cmd = connection.CreateCommand();
        cmd.CommandText =
            $"DECLARE @cookie VARBINARY(8000); EXECUTE AS USER = N'{userName}' WITH COOKIE INTO @cookie; SELECT @cookie;";
        var result = await cmd.ExecuteScalarAsync(ct);
        return result as byte[] ?? throw new InvalidOperationException($"No se pudo cambiar a la identidad '{userName}'.");
    }
}
