using FLSolutions.Core.Admin;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Admin;

public class PlanesModel(RequestContext ctx, IPlanAdminService plans, IAuditQueryService audit) : AdminPage(ctx)
{
    public IReadOnlyList<PlanRow> Plans { get; private set; } = [];
    public IReadOnlyList<PlatformAuditRow> History { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
    {
        Plans = await plans.ListAsync(Actor, ct);
        History = await audit.ListPlatformAsync(Actor, "subscription_plan", 30, ct);
    }

    public async Task<IActionResult> OnPostCreateAsync(string? planCode, string? name, int? maxUnits, CancellationToken ct)
    {
        Flash(await plans.CreateAsync(Actor, new PlanInput(planCode, name, maxUnits, IsActive: true), ct), "Plan creado.");
        return RedirectToPage();
    }

    public async Task<IActionResult> OnPostSaveAsync(int planId, string? name, int? maxUnits, bool isActive, CancellationToken ct)
    {
        Flash(await plans.UpdateAsync(Actor, planId, new PlanInput(null, name, maxUnits, isActive), ct), "Plan guardado.");
        return RedirectToPage();
    }
}
