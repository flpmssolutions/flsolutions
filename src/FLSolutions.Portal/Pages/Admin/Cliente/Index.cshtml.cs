using FLSolutions.Core.Admin;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Admin.Cliente;

public class IndexModel(RequestContext ctx, ITenantAdminService tenants, IPlanAdminService plans, IAuditQueryService audit) : AdminPage(ctx)
{
    [BindProperty(SupportsGet = true)]
    public int Id { get; set; }

    public TenantDetail Tenant { get; private set; } = null!;
    public IReadOnlyList<TenantAdminMember> Members { get; private set; } = [];
    public IReadOnlyList<PlanRow> Plans { get; private set; } = [];
    public IReadOnlyList<AuditRow> Events { get; private set; } = [];

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        var tenant = await tenants.GetAsync(Actor, Id, ct);
        if (tenant is null) return NotFound();

        Tenant = tenant;
        Members = await tenants.ListMembersAsync(Actor, Id, ct);
        // Los planes desactivados no se ofrecen, salvo el que el cliente ya tiene.
        Plans = (await plans.ListAsync(Actor, ct)).Where(p => p.IsActive || p.PlanId == tenant.PlanId).ToList();
        Events = await audit.ListTenantAsync(Actor, Id, 50, ct);
        return Page();
    }

    public async Task<IActionResult> OnPostSubscriptionAsync(string? status, int? planId, int? contractedUnits, DateOnly? trialEndsOn,
        string? notes, CancellationToken ct)
    {
        var result = await tenants.UpdateSubscriptionAsync(Actor, Id, new SubscriptionInput(status, planId, contractedUnits, trialEndsOn, notes), ct);
        if (!result.Ok && result.Error == "El cliente no existe.") return NotFound();
        Flash(result, status == SubscriptionStatuses.Suspended
            ? "Suscripción guardada. El cliente quedó en solo lectura: ve sus datos pero no puede cargar archivos ni hacer cambios."
            : "Suscripción guardada.");
        return RedirectToPage(new { id = Id });
    }
}
