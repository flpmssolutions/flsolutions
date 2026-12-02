using FLSolutions.Core.Imports;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Configuracion;

public class MapeosModel(RequestContext ctx, IMappingService mappings) : PortalPage(ctx)
{
    public IReadOnlyList<MappingListItem> Mappings { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
        => Mappings = await mappings.ListAsync(Scope, ct);

    public async Task<IActionResult> OnPostStatusAsync(int mappingId, bool active, CancellationToken ct)
    {
        Flash(await mappings.SetActiveAsync(Scope, mappingId, active, ct),
            active ? "Formato activado: los archivos con esas columnas se vuelven a reconocer solos."
                   : "Formato desactivado: ya no se reconoce solo. Sus cargas anteriores no cambian.");
        return RedirectToPage();
    }
}
