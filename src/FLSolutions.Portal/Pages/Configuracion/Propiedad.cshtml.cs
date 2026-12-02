using FLSolutions.Core.Config;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Configuracion;

public class PropiedadModel(RequestContext ctx, IPropertyService properties) : PortalPage(ctx)
{
    [BindProperty(SupportsGet = true)]
    public int Id { get; set; }

    public PropertyDetail Property { get; private set; } = null!;
    public IReadOnlyList<UnitRow> Units { get; private set; } = [];
    public IReadOnlyList<ListingRow> Listings { get; private set; } = [];
    public IReadOnlyList<Option> Countries { get; private set; } = [];
    public IReadOnlyList<Option> SourceSystems { get; private set; } = [];
    public UnitUsage Usage { get; private set; } = new(0, null);

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        // Una propiedad de otro cliente no existe para este: el RLS no la devuelve.
        var property = await properties.GetAsync(Scope, Id, ct);
        if (property is null) return NotFound();

        Property = property;
        Units = await properties.ListUnitsAsync(Scope, Id, ct);
        Listings = await properties.ListListingsAsync(Scope, Id, ct);
        Countries = await properties.ListCountriesAsync(ct);
        SourceSystems = await properties.ListSourceSystemsAsync(ct);
        Usage = await properties.GetUnitUsageAsync(Scope, ct);
        return Page();
    }

    public async Task<IActionResult> OnPostSaveAsync(string? name, string? city, string? countryCode, string? timeZone, string? currency,
        bool excludeOwnerBlock, CancellationToken ct)
    {
        Flash(await properties.UpdateAsync(Scope, Id, new PropertyInput(name, city, countryCode, timeZone, currency, excludeOwnerBlock), ct),
            "Cambios guardados.");
        return RedirectToPage(new { id = Id });
    }

    public async Task<IActionResult> OnPostStatusAsync(bool active, CancellationToken ct)
    {
        Flash(await properties.SetStatusAsync(Scope, Id, active, ct),
            active ? "Propiedad activada. Los indicadores se actualizan en unos minutos." : "Propiedad desactivada. Sus datos se conservan.");
        return RedirectToPage(new { id = Id });
    }

    public async Task<IActionResult> OnPostAddUnitAsync(string? name, int? capacity, CancellationToken ct)
    {
        Flash(await properties.AddUnitAsync(Scope, Id, new UnitInput(name, capacity), ct), "Unidad agregada.");
        return RedirectToPage(new { id = Id });
    }

    public async Task<IActionResult> OnPostSaveUnitAsync(int unitId, string? name, int? capacity, CancellationToken ct)
    {
        Flash(await properties.UpdateUnitAsync(Scope, unitId, new UnitInput(name, capacity), ct), "Unidad guardada.");
        return RedirectToPage(new { id = Id });
    }

    public async Task<IActionResult> OnPostUnitStatusAsync(int unitId, bool active, CancellationToken ct)
    {
        Flash(await properties.SetUnitStatusAsync(Scope, unitId, active, ct),
            active ? "Unidad activada. Los indicadores se actualizan en unos minutos." : "Unidad desactivada. Su historial se conserva.");
        return RedirectToPage(new { id = Id });
    }

    public async Task<IActionResult> OnPostLinkAsync(int unitId, string? sourceSystemCode, string? sourceUnitRef, CancellationToken ct)
    {
        Flash(await properties.LinkListingAsync(Scope, unitId, sourceSystemCode, sourceUnitRef, ct),
            "Anuncio vinculado. Las próximas cargas van a reconocerlo.");
        return RedirectToPage(new { id = Id });
    }
}
