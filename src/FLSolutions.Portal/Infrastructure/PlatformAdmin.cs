using FLSolutions.Core.Admin;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc.RazorPages;
using Microsoft.Extensions.Options;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>Quiénes del equipo de FL pueden entrar a la administración interna (portal-admin, D1).</summary>
public sealed class AdminOptions
{
    public const string SectionName = "Admin";

    /// <summary>Emails con acceso a /Admin. Vacío = nadie entra.</summary>
    public string[] Emails { get; set; } = [];
}

public interface IPlatformAdminDirectory
{
    bool IsAdmin(string? email);
}

public sealed class PlatformAdminDirectory(IOptionsMonitor<AdminOptions> options) : IPlatformAdminDirectory
{
    public bool IsAdmin(string? email)
        => !string.IsNullOrWhiteSpace(email)
           && options.CurrentValue.Emails.Any(e => string.Equals(e?.Trim(), email.Trim(), StringComparison.OrdinalIgnoreCase));
}

public sealed class PlatformAdminRequirement : IAuthorizationRequirement;

/// <summary>Sesión iniciada y email en la lista. No depende de ningún cliente elegido.</summary>
public sealed class PlatformAdminHandler(RequestContext requestContext, IPlatformAdminDirectory admins)
    : AuthorizationHandler<PlatformAdminRequirement>
{
    protected override Task HandleRequirementAsync(AuthorizationHandlerContext context, PlatformAdminRequirement requirement)
    {
        if (requestContext.User is { } user && admins.IsAdmin(user.Email))
            context.Succeed(requirement);
        return Task.CompletedTask;
    }
}

/// <summary>
/// Base de las páginas de /Admin: el actor sale de la sesión ya autorizada por la política <c>PlatformAdmin</c>.
/// Igual que <see cref="PortalPage"/>, cada formulario termina en un aviso y una redirección.
/// </summary>
public abstract class AdminPage(RequestContext ctx) : PageModel
{
    protected AdminActor Actor => new(ctx.User!.UserAccountId, ctx.User.Email);

    protected void Flash(Core.Common.OpResult result, string okMessage)
    {
        if (result.Ok) TempData[PortalPage.OkKey] = okMessage;
        else TempData[PortalPage.ErrorKey] = result.Error;
    }

    protected void Flash<T>(Core.Common.OpResult<T> result, string okMessage)
    {
        if (result.Ok) TempData[PortalPage.OkKey] = okMessage;
        else TempData[PortalPage.ErrorKey] = result.Error;
    }
}
