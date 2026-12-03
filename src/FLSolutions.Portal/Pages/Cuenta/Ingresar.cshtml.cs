using FLSolutions.Core.Tenancy;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace FLSolutions.Portal.Pages.Cuenta;

public class IngresarModel(ITenantAccessService access, IServiceProvider services) : PageModel
{
    /// <summary>Usuarios de prueba. <c>null</c> fuera de Development: ahí el ingreso de desarrollo no existe.</summary>
    public IReadOnlyList<UserIdentity>? DevUsers { get; private set; }

    [BindProperty(SupportsGet = true)]
    public string? ReturnUrl { get; set; }

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        if (User.Identity?.IsAuthenticated == true)
            return LocalRedirect(SafeReturnUrl());

        var directory = services.GetService<IDevLoginDirectory>();
        if (directory is not null)
            DevUsers = await directory.ListAsync(ct);
        return Page();
    }

    public async Task<IActionResult> OnPostAsync(int userAccountId, CancellationToken ct)
    {
        var directory = services.GetService<IDevLoginDirectory>();
        if (directory is null)
            return NotFound();

        var user = (await directory.ListAsync(ct)).FirstOrDefault(u => u.UserAccountId == userAccountId);
        if (user is null)
            return BadRequest();

        // Con un solo cliente se entra directo; con varios, elige en la pantalla siguiente.
        var tenants = await access.ListForUserAsync(user.UserAccountId, ct);
        await PortalClaims.SignInAsync(HttpContext, user, tenants.Count == 1 ? tenants[0].TenantId : null);
        await access.RecordLoginAsync(user.UserAccountId, ct);

        // El equipo de FL no pertenece a ningún cliente: entra directo a la administración interna.
        if (tenants.Count == 0 && ReturnUrl is null && services.GetRequiredService<IPlatformAdminDirectory>().IsAdmin(user.Email))
            return LocalRedirect("/Admin");
        return LocalRedirect(SafeReturnUrl());
    }

    private string SafeReturnUrl() => Url.IsLocalUrl(ReturnUrl) ? ReturnUrl! : "/";
}
