using FLSolutions.Core.Config;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages;

public class PreferenciasModel(RequestContext ctx, IPreferencesService preferences) : PortalPage(ctx)
{
    public UserPreferences Preferences { get; private set; } = null!;

    public async Task OnGetAsync(CancellationToken ct) => Preferences = await preferences.GetAsync(Scope, ct);

    public async Task<IActionResult> OnPostSummaryAsync(string? summaryFrequency, CancellationToken ct)
    {
        Flash(await preferences.SaveAsync(Scope, summaryFrequency, isEmailEnabled: true, ct), "Preferencia guardada.");
        return RedirectToPage();
    }

    public async Task<IActionResult> OnPostCurrenciesAsync(string? currency1, string? currency2, CancellationToken ct)
    {
        // Las monedas son de toda la cuenta: solo las cambia un administrador.
        if (!Tenant.IsAdmin) return Forbid();

        Flash(await preferences.SaveCurrenciesAsync(Scope, currency1, currency2, ct),
            "Monedas guardadas. El inicio ya las usa; el tablero las toma en su próxima actualización.");
        return RedirectToPage();
    }
}
