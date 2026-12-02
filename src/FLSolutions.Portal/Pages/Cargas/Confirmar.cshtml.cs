using FLSolutions.Core.Imports;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Cargas;

public class ConfirmarModel(RequestContext ctx, IUploadService uploads, IMappingService mappings) : PortalPage(ctx)
{
    [BindProperty(SupportsGet = true)]
    public int Id { get; set; }

    public UploadDetail Upload { get; private set; } = null!;
    public int RowCount { get; private set; }
    public MappingPreview? Preview { get; private set; }
    public IdenticalUpload? Identical { get; private set; }
    public string? FileProblem { get; private set; }

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        var upload = await uploads.GetAsync(Scope, Id, ct);
        if (upload is null) return NotFound();
        if (!upload.CanConfirm) return RedirectToPage("Detalle", new { id = Id });

        Upload = upload;
        Identical = await uploads.FindIdenticalCompletedAsync(Scope, Id, ct);

        var file = await uploads.ReadFileAsync(Scope, upload, ct);
        var mapping = await mappings.GetVersionAsync(Scope, upload.MappingVersionId!.Value, ct);
        if (!file.Ok || mapping is null)
        {
            FileProblem = file.Error ?? "No pudimos leer el formato guardado de esta carga.";
            return Page();
        }

        RowCount = file.Value!.Rows.Count;
        Preview = await mappings.PreviewAsync(file.Value, mapping, ct);
        return Page();
    }

    public async Task<IActionResult> OnPostConfirmAsync(CancellationToken ct)
    {
        var result = await uploads.ConfirmAsync(Scope, Id, ct);
        if (!result.Ok && result.Error == UploadService.NotFoundMessage) return NotFound();
        Flash(result, "Carga confirmada. La estamos procesando: en unos segundos ves el resultado acá.");
        return RedirectToPage("Detalle", new { id = Id });
    }

    public async Task<IActionResult> OnPostCancelAsync(CancellationToken ct)
    {
        var result = await uploads.CancelAsync(Scope, Tenant.IsAdmin, Id, ct);
        if (!result.Ok && result.Error == UploadService.NotFoundMessage) return NotFound();
        Flash(result, "Carga cancelada. No se procesó nada.");
        return result.Ok ? RedirectToPage("Index") : RedirectToPage("Detalle", new { id = Id });
    }
}
