using FLSolutions.Core.Admin;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Admin;

public class AjustesModel(RequestContext ctx, ISettingsAdminService settings, IAuditQueryService audit) : AdminPage(ctx)
{
    public IReadOnlyList<(SettingDefinition Definition, string Value, string? Description, DateTime UpdatedAtUtc)> Settings { get; private set; } = [];
    public IReadOnlyList<PlatformAuditRow> History { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
    {
        Settings = await settings.ListAsync(Actor, ct);
        History = await audit.ListPlatformAsync(Actor, "platform_setting", 30, ct);
    }

    public async Task<IActionResult> OnPostAsync(string key, string? value, CancellationToken ct)
    {
        Flash(await settings.UpdateAsync(Actor, key, value, ct), "Ajuste guardado. Se aplica de inmediato en todos los clientes.");
        return RedirectToPage();
    }
}
