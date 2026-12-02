using System.Text.RegularExpressions;

namespace FLSolutions.Core.Data;

/// <summary>Identidad de base con la que se abre una conexión. Cada una corresponde a un rol de SQL.</summary>
public enum DbRole
{
    /// <summary>Rol <c>app_portal</c>: lo que hace un usuario desde el portal.</summary>
    Portal,

    /// <summary>Rol <c>app_job</c>: validación e importación de cargas y cálculo de KPIs.</summary>
    Job,

    /// <summary>Rol <c>platform_admin</c>: administración interna de FL (ve todos los clientes).</summary>
    Admin,
}

public sealed class DatabaseOptions
{
    public const string SectionName = "Database";

    public DbIdentityOptions Portal { get; set; } = new();
    public DbIdentityOptions Job { get; set; } = new();
    public DbIdentityOptions Admin { get; set; } = new();

    public DbIdentityOptions For(DbRole role) => role switch
    {
        DbRole.Portal => Portal,
        DbRole.Job => Job,
        DbRole.Admin => Admin,
        _ => throw new ArgumentOutOfRangeException(nameof(role)),
    };
}

public sealed partial class DbIdentityOptions
{
    public string ConnectionString { get; set; } = "";

    /// <summary>
    /// Solo dev: usuario de base sin login al que se cambia con <c>EXECUTE AS USER</c> después de conectar.
    /// En prod queda vacío porque la conexión ya entra con la identidad del rol.
    /// </summary>
    public string? ExecuteAsUser { get; set; }

    public void Validate(DbRole role)
    {
        if (string.IsNullOrWhiteSpace(ConnectionString))
            throw new InvalidOperationException($"Falta Database:{role}:ConnectionString en la configuración.");
        if (!string.IsNullOrEmpty(ExecuteAsUser) && !SafeUserName().IsMatch(ExecuteAsUser))
            throw new InvalidOperationException($"Database:{role}:ExecuteAsUser solo admite letras, números y guion bajo.");
    }

    [GeneratedRegex("^[A-Za-z0-9_]{1,100}$")]
    private static partial Regex SafeUserName();
}
