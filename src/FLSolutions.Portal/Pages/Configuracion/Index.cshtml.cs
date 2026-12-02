using FLSolutions.Core.Config;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Configuracion;

public class IndexModel(RequestContext ctx, IPropertyService properties) : PortalPage(ctx)
{
    public IReadOnlyList<PropertySummary> Properties { get; private set; } = [];
    public IReadOnlyList<Option> Countries { get; private set; } = [];
    public UnitUsage Usage { get; private set; } = new(0, null);

    public async Task OnGetAsync(CancellationToken ct)
    {
        Properties = await properties.ListAsync(Scope, ct);
        Countries = await properties.ListCountriesAsync(ct);
        Usage = await properties.GetUnitUsageAsync(Scope, ct);
    }

    public async Task<IActionResult> OnPostAsync(string? name, string? city, string? countryCode, string? timeZone, string? currency, CancellationToken ct)
    {
        var result = await properties.CreateAsync(Scope, new PropertyInput(name, city, countryCode, timeZone, currency, ExcludeOwnerBlock: true), ct);
        Flash(result, "Propiedad creada. Ahora agregale sus unidades.");
        return result.Ok ? RedirectToPage("Propiedad", new { id = result.Value }) : RedirectToPage();
    }
}
