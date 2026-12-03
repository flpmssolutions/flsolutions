using System.Data;
using System.Globalization;
using System.Text.Json;
using Dapper;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Admin;

/// <summary>
/// Usuario del equipo de FL que opera la administración interna. Solo lo arma el portal después de comprobar que
/// su email está en <c>Admin:Emails</c> (política <c>PlatformAdmin</c>).
/// </summary>
public sealed record AdminActor(int UserAccountId, string Email);

public sealed record TenantRow(
    int TenantId, string Name, string CountryCode, string BaseCurrency, DateTime CreatedAtUtc,
    string? SubscriptionStatus, string? SubscriptionStatusName, string? PlanName,
    int ActiveUnits, int? ContractedUnits, int? PlanMaxUnits, DateTime? TrialEndsOn)
{
    /// <summary>Tope efectivo: las contratadas o, si no se cargaron, el máximo del plan.</summary>
    public int? UnitLimit => ContractedUnits ?? PlanMaxUnits;
    public bool IsSuspended => SubscriptionStatus == SubscriptionStatuses.Suspended;
}

public sealed record TenantDetail(
    int TenantId, string Name, string CountryCode, string BaseCurrency, string ReportCurrency1, string ReportCurrency2,
    DateTime CreatedAtUtc, int? SubscriptionId, string? SubscriptionStatus, int? PlanId, string? PlanName,
    int? ContractedUnits, int? PlanMaxUnits, DateTime? TrialEndsOn, DateTime? SuspendedAtUtc, string? Notes,
    DateTime? StartedOn, int ActiveUnits)
{
    public int? UnitLimit => ContractedUnits ?? PlanMaxUnits;
}

public sealed record TenantAdminMember(string Email, string? DisplayName, string RoleCode, string StatusCode, DateTime? LastLoginAtUtc);

public sealed record NewTenantInput(
    string? Name, string? CountryCode, string? BaseCurrency, string? ReportCurrency1, string? ReportCurrency2,
    int? PlanId, string? Status, DateOnly? TrialEndsOn, int? ContractedUnits, string? AdminEmail, string? AdminName);

public sealed record SubscriptionInput(string? Status, int? PlanId, int? ContractedUnits, DateOnly? TrialEndsOn, string? Notes);

public sealed record PlanRow(int PlanId, string PlanCode, string Name, int? MaxUnits, bool IsActive, int Subscriptions);

public sealed record PlanInput(string? PlanCode, string? Name, int? MaxUnits, bool IsActive);

public sealed record AuditRow(
    DateTime OccurredAtUtc, string ActorKind, string? ActorEmail, string ActorLogin, string Action,
    string ResourceType, string? ResourceId, string Result, string? Details);

public sealed record PlatformAuditRow(
    DateTime OccurredAtUtc, string? ActorEmail, string ActorLogin, string Action, string ResourceType, string? ResourceId, string? Details);

public static class SubscriptionStatuses
{
    public const string Trial = "trial";
    public const string Active = "active";
    public const string Suspended = "suspended";

    public static readonly IReadOnlyList<(string Code, string Name)> All =
        [(Trial, "En prueba"), (Active, "Activa"), (Suspended, "Suspendida")];

    public static bool IsValid(string? code) => All.Any(s => s.Code == code);
    public static string Name(string? code) => All.FirstOrDefault(s => s.Code == code).Name ?? code ?? "Sin suscripción";
}

/// <summary>Tipo de un ajuste de la plataforma, para validar lo que se guarda.</summary>
public enum SettingKind { Url, Integer }

public sealed record SettingDefinition(string Key, string Label, SettingKind Kind, int Min = 0, int Max = 0, bool Editable = true);

/// <summary>
/// Ajustes de la plataforma que se pueden tocar desde la administración (D8). Lo que no está acá no se edita.
/// <c>guest_min_group_size</c> se muestra pero no se edita: la decisión vigente es no bajar el umbral de privacidad.
/// </summary>
public static class PlatformSettingCatalog
{
    public static readonly IReadOnlyList<SettingDefinition> All =
    [
        new("powerbi_report_url", "URL del tablero de Power BI", SettingKind.Url),
        new("alert_days_without_upload", "Días sin cargas para avisar", SettingKind.Integer, 1, 365),
        new("alert_estimated_nights_pct", "% de noches estimadas para avisar", SettingKind.Integer, 1, 100),
        new("alert_unit_idle_days", "Días sin reservas de una unidad para avisar", SettingKind.Integer, 1, 730),
        new("guest_min_group_size", "Umbral de agregación de huéspedes", SettingKind.Integer, Editable: false),
    ];

    public static SettingDefinition? Get(string key) => All.FirstOrDefault(s => s.Key == key);

    /// <summary>Valor normalizado para guardar, o el motivo por el que no se puede.</summary>
    public static (string? Value, string? Error) Validate(SettingDefinition setting, string? raw)
    {
        var value = raw?.Trim() ?? "";
        switch (setting.Kind)
        {
            case SettingKind.Url:
                if (value.Length == 0) return ("", null);
                if (value.Length > 400) return (null, "La dirección es demasiado larga.");
                return Uri.TryCreate(value, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps
                    ? (value, null)
                    : (null, "Tiene que ser una dirección https completa (o vacía para deshabilitar el botón).");
            case SettingKind.Integer:
                return int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var number)
                       && number >= setting.Min && number <= setting.Max
                    ? (number.ToString(CultureInfo.InvariantCulture), null)
                    : (null, $"Tiene que ser un número entero entre {setting.Min} y {setting.Max}.");
            default:
                return (null, "Ajuste desconocido.");
        }
    }
}

/// <summary>Auditoría de lo que no pertenece a ningún cliente (ajustes y planes), en la misma transacción que el cambio.</summary>
public static class PlatformAudit
{
    public static Task WriteAsync(SqlConnection db, IDbTransaction tx, AdminActor actor, string action, string resourceType,
        object? resourceId, object? details, CancellationToken ct)
        => db.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO ops.platform_audit_event (actor_user_account_id, action, resource_type, resource_id, details)
            VALUES (@userId, @action, @resourceType, @resourceId, @details);
            """,
            new
            {
                userId = actor.UserAccountId,
                action,
                resourceType,
                resourceId = resourceId?.ToString(),
                details = details is null ? null : JsonSerializer.Serialize(details),
            },
            tx, cancellationToken: ct));
}
