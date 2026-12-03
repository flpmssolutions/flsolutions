using FLSolutions.Core.Admin;
using FLSolutions.Core.Config;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Admin.Cliente;

public class NuevoModel(RequestContext ctx, ITenantAdminService tenants, IPlanAdminService plans, IPropertyService catalogs) : AdminPage(ctx)
{
    [BindProperty] public string? Name { get; set; }
    [BindProperty] public string CountryCode { get; set; } = "AR";
    [BindProperty] public string BaseCurrency { get; set; } = "ARS";
    [BindProperty] public string ReportCurrency1 { get; set; } = "ARS";
    [BindProperty] public string ReportCurrency2 { get; set; } = "USD";
    [BindProperty] public int? PlanId { get; set; }
    [BindProperty] public string Status { get; set; } = SubscriptionStatuses.Trial;
    [BindProperty] public DateOnly? TrialEndsOn { get; set; } = DateOnly.FromDateTime(DateTime.Today.AddDays(30));
    [BindProperty] public int? ContractedUnits { get; set; }
    [BindProperty] public string? AdminEmail { get; set; }
    [BindProperty] public string? AdminName { get; set; }

    public IReadOnlyList<PlanRow> ActivePlans { get; private set; } = [];
    public IReadOnlyList<Option> Countries { get; private set; } = [];
    public string? Problem { get; private set; }

    private async Task LoadAsync(CancellationToken ct)
    {
        ActivePlans = (await plans.ListAsync(Actor, ct)).Where(p => p.IsActive).ToList();
        Countries = await catalogs.ListCountriesAsync(ct);
    }

    public async Task OnGetAsync(CancellationToken ct) => await LoadAsync(ct);

    public async Task<IActionResult> OnPostAsync(CancellationToken ct)
    {
        var result = await tenants.CreateAsync(Actor, new NewTenantInput(
            Name, CountryCode, BaseCurrency, ReportCurrency1, ReportCurrency2, PlanId, Status, TrialEndsOn, ContractedUnits, AdminEmail, AdminName), ct);
        if (result.Ok)
        {
            TempData[PortalPage.OkKey] = $"Cliente creado. {AdminEmail?.Trim()} quedó invitado como administrador: entra con ese email.";
            return RedirectToPage("Index", new { id = result.Value });
        }

        // Se vuelve a mostrar el formulario con lo cargado y el motivo.
        Problem = result.Error;
        await LoadAsync(ct);
        return Page();
    }
}
