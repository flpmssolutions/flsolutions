namespace FLSolutions.Core.Tenancy;

/// <summary>Usuario y cliente con los que trabaja un pedido. El cliente ya fue verificado en el servidor.</summary>
public readonly record struct TenantScope(int UserAccountId, int TenantId);

public sealed record UserIdentity(int UserAccountId, string Email, string DisplayName);

/// <summary>Acceso vigente de un usuario a un cliente: membresía activa, rol y estado de la suscripción.</summary>
public sealed record TenantAccess(
    int TenantId,
    string TenantName,
    string RoleCode,
    string? SubscriptionStatus,
    string ReportCurrency1,
    string ReportCurrency2,
    int? ContractedUnits)
{
    public const string AdminRole = "admin";
    public const string MemberRole = "member";

    public bool IsAdmin => RoleCode == AdminRole;

    /// <summary>Suscripción suspendida: el cliente ve todo pero no puede escribir.</summary>
    public bool IsSuspended => SubscriptionStatus == "suspended";

    public string RoleName => IsAdmin ? "Administrador" : "Miembro";
}
