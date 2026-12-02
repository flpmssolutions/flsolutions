using FLSolutions.Core.Config;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Configuracion;

public class UsuariosModel(RequestContext ctx, IUserService users) : PortalPage(ctx)
{
    public IReadOnlyList<MemberRow> Members { get; private set; } = [];
    public int CurrentUserId => Ctx.User!.UserAccountId;

    public async Task OnGetAsync(CancellationToken ct) => Members = await users.ListAsync(Scope, ct);

    public async Task<IActionResult> OnPostInviteAsync(string? email, string? displayName, string? roleCode, CancellationToken ct)
    {
        var result = await users.InviteAsync(Scope, email, displayName, roleCode, ct);
        Flash(result, result.Value ?? "");
        return RedirectToPage();
    }

    public async Task<IActionResult> OnPostRoleAsync(int userAccountId, string? roleCode, CancellationToken ct)
    {
        Flash(await users.ChangeRoleAsync(Scope, userAccountId, roleCode, ct), "Rol actualizado.");
        return RedirectToPage();
    }

    public async Task<IActionResult> OnPostStatusAsync(int userAccountId, bool active, CancellationToken ct)
    {
        Flash(await users.SetStatusAsync(Scope, userAccountId, active, ct),
            active ? "Usuario habilitado de nuevo." : "Usuario deshabilitado. Ya no puede entrar a esta cuenta.");
        return RedirectToPage();
    }
}
