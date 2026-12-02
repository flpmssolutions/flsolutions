using System.Globalization;
using System.Security.Claims;
using FLSolutions.Core.Tenancy;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>
/// Usuario y cliente del pedido en curso. Lo llena <see cref="TenantContextMiddleware"/> después de comprobar
/// en la base que la membresía sigue activa: nada de esto se toma de lo que manda el navegador.
/// </summary>
public sealed class RequestContext
{
    public UserIdentity? User { get; set; }
    public TenantAccess? Tenant { get; set; }

    public TenantScope Scope => User is not null && Tenant is not null
        ? new TenantScope(User.UserAccountId, Tenant.TenantId)
        : throw new InvalidOperationException("Este pedido no tiene un cliente seleccionado.");
}

public static class PortalClaims
{
    public const string TenantId = "fl:tenant_id";

    public static ClaimsPrincipal Build(UserIdentity user, int? tenantId)
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, user.UserAccountId.ToString(CultureInfo.InvariantCulture)),
            new(ClaimTypes.Email, user.Email),
            new(ClaimTypes.Name, user.DisplayName),
        };
        if (tenantId is not null)
            claims.Add(new Claim(TenantId, tenantId.Value.ToString(CultureInfo.InvariantCulture)));

        return new ClaimsPrincipal(new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme));
    }

    public static UserIdentity? ReadUser(ClaimsPrincipal principal)
    {
        if (principal.Identity?.IsAuthenticated != true) return null;
        if (!int.TryParse(principal.FindFirstValue(ClaimTypes.NameIdentifier), NumberStyles.None, CultureInfo.InvariantCulture, out var id))
            return null;
        return new UserIdentity(id, principal.FindFirstValue(ClaimTypes.Email) ?? "", principal.FindFirstValue(ClaimTypes.Name) ?? "");
    }

    public static int? ReadTenantId(ClaimsPrincipal principal)
        => int.TryParse(principal.FindFirstValue(TenantId), NumberStyles.None, CultureInfo.InvariantCulture, out var id) ? id : null;

    /// <summary>Emite la cookie de sesión. El cliente elegido viaja firmado y se vuelve a verificar en cada pedido.</summary>
    public static Task SignInAsync(HttpContext context, UserIdentity user, int? tenantId)
        => context.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme, Build(user, tenantId));
}
