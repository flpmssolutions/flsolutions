using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace FLSolutions.Portal.Infrastructure;

public static class Policies
{
    /// <summary>Solo el rol <c>admin</c> del cliente: configuración, usuarios y mapeos.</summary>
    public const string TenantAdmin = "TenantAdmin";

    /// <summary>Equipo de FL (lista <c>Admin:Emails</c>): administración interna en /Admin.</summary>
    public const string PlatformAdmin = "PlatformAdmin";
}

public sealed class TenantAdminRequirement : IAuthorizationRequirement;

public sealed class TenantAdminHandler(RequestContext requestContext) : AuthorizationHandler<TenantAdminRequirement>
{
    protected override Task HandleRequirementAsync(AuthorizationHandlerContext context, TenantAdminRequirement requirement)
    {
        if (requestContext.Tenant?.IsAdmin == true)
            context.Succeed(requirement);
        return Task.CompletedTask;
    }
}

/// <summary>
/// Suscripción suspendida ⇒ portal en solo lectura. El bloqueo se hace acá, en el servidor, para todos los
/// formularios: esconder botones no alcanza. Las páginas de cuenta (salir, cambiar de cliente) siguen andando.
/// </summary>
public sealed class ReadOnlySubscriptionFilter(RequestContext requestContext) : IAsyncPageFilter
{
    public Task OnPageHandlerSelectionAsync(PageHandlerSelectedContext context) => Task.CompletedTask;

    public async Task OnPageHandlerExecutionAsync(PageHandlerExecutingContext context, PageHandlerExecutionDelegate next)
    {
        var request = context.HttpContext.Request;
        var isWrite = !HttpMethods.IsGet(request.Method) && !HttpMethods.IsHead(request.Method);
        // La administración interna no trabaja dentro de un cliente: la suspensión del cliente elegido no la afecta.
        var isExempt = request.Path.StartsWithSegments("/Cuenta", StringComparison.OrdinalIgnoreCase)
                       || request.Path.StartsWithSegments("/Admin", StringComparison.OrdinalIgnoreCase);

        if (isWrite && !isExempt && requestContext.Tenant?.IsSuspended == true)
        {
            context.Result = new RedirectToPageResult("/Cuenta/SoloLectura");
            return;
        }

        await next();
    }
}
