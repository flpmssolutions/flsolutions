using FLSolutions.Core.Tenancy;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>
/// En cada pedido con sesión, vuelve a comprobar en la base que el usuario tiene una membresía activa en el
/// cliente elegido. Si la perdió (o lo desactivaron), el efecto es inmediato: vuelve a elegir cliente.
/// </summary>
public sealed class TenantContextMiddleware(RequestDelegate next)
{
    private const string TenantSelectionPath = "/Cuenta/Cliente";

    public async Task InvokeAsync(HttpContext context, RequestContext requestContext, ITenantAccessService access)
    {
        var user = PortalClaims.ReadUser(context.User);
        if (user is null)
        {
            await next(context);
            return;
        }

        requestContext.User = user;
        var tenantId = PortalClaims.ReadTenantId(context.User);

        if (tenantId is not null)
        {
            var tenant = await access.GetAsync(user.UserAccountId, tenantId.Value, context.RequestAborted);
            if (tenant is null)
            {
                await PortalClaims.SignInAsync(context, user, tenantId: null);
                context.Response.Redirect(TenantSelectionPath);
                return;
            }

            requestContext.Tenant = tenant;
        }
        else if (RequiresTenant(context.Request.Path))
        {
            context.Response.Redirect(TenantSelectionPath);
            return;
        }

        await next(context);
    }

    /// <summary>
    /// Las páginas de cuenta, la de error y la administración interna (equipo de FL, que no pertenece a ningún
    /// cliente) funcionan sin un cliente elegido.
    /// </summary>
    private static bool RequiresTenant(PathString path)
        => !path.StartsWithSegments("/Cuenta", StringComparison.OrdinalIgnoreCase)
           && !path.StartsWithSegments("/Error", StringComparison.OrdinalIgnoreCase)
           && !path.StartsWithSegments("/Admin", StringComparison.OrdinalIgnoreCase);
}
