using FLSolutions.Core.Admin;
using FLSolutions.Portal.Infrastructure;

namespace FLSolutions.Portal.Pages.Admin;

public class IndexModel(RequestContext ctx, ITenantAdminService tenants) : AdminPage(ctx)
{
    public IReadOnlyList<TenantRow> Tenants { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
        => Tenants = await tenants.ListAsync(Actor, ct);
}
