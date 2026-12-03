using FLSolutions.Core.Tenancy;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace FLSolutions.Portal.Pages.Cuenta;

/// <summary>Elegir con qué cliente trabajar, para usuarios que pertenecen a más de uno.</summary>
public class ClienteModel(RequestContext ctx, ITenantAccessService access, IPlatformAdminDirectory admins) : PageModel
{
    public IReadOnlyList<TenantAccess> Tenants { get; private set; } = [];
    public int? CurrentTenantId => ctx.Tenant?.TenantId;
    public bool IsPlatformAdmin => admins.IsAdmin(ctx.User?.Email);

    public async Task OnGetAsync(CancellationToken ct)
        => Tenants = await access.ListForUserAsync(ctx.User!.UserAccountId, ct);

    public async Task<IActionResult> OnPostAsync(int tenantId, CancellationToken ct)
    {
        // El cliente pedido se comprueba contra las membresías activas del usuario: no alcanza con mandar un número.
        var user = ctx.User!;
        var tenant = await access.GetAsync(user.UserAccountId, tenantId, ct);
        if (tenant is null)
            return Forbid();

        await PortalClaims.SignInAsync(HttpContext, user, tenant.TenantId);
        return RedirectToPage("/Index");
    }
}
