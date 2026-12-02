using FLSolutions.Core.Imports;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Cargas;

// El servicio rechaza más de 10 MB con un mensaje claro; el límite del pedido deja margen para el resto del formulario.
[RequestSizeLimit(UploadLimit)]
[RequestFormLimits(MultipartBodyLengthLimit = UploadLimit)]
public class IndexModel(RequestContext ctx, IUploadService uploads) : PortalPage(ctx)
{
    private const long UploadLimit = TabularReader.MaxFileBytes + 1024 * 1024;

    public IReadOnlyList<UploadSummary> Uploads { get; private set; } = [];

    public async Task OnGetAsync(CancellationToken ct)
        => Uploads = await uploads.ListAsync(Scope, ct);

    public async Task<IActionResult> OnPostAsync(IFormFile? archivo, CancellationToken ct)
    {
        if (archivo is null || archivo.Length == 0)
        {
            TempData[ErrorKey] = "Elegí un archivo para subir.";
            return RedirectToPage();
        }

        await using var stream = archivo.OpenReadStream();
        var result = await uploads.CreateAsync(Scope, archivo.FileName, stream, ct);
        if (!result.Ok)
        {
            TempData[ErrorKey] = result.Error;
            return RedirectToPage();
        }

        var created = result.Value!;
        if (created.StatusCode == UploadStatus.RequiresConfirmation)
        {
            TempData[OkKey] = "Reconocimos el formato del archivo. Revisá la vista previa y confirmá la carga.";
            return RedirectToPage("Confirmar", new { id = created.UploadId });
        }

        // Formato nuevo: un administrador lo define; un miembro ve la carga esperando.
        if (Tenant.IsAdmin)
        {
            TempData[OkKey] = "Es la primera vez que subís un archivo con este formato. Indicanos qué es cada columna.";
            return RedirectToPage("Mapeo", new { id = created.UploadId });
        }

        TempData[OkKey] = "Recibimos el archivo. Es un formato nuevo: un administrador de tu cuenta tiene que definirlo antes de procesarlo.";
        return RedirectToPage("Detalle", new { id = created.UploadId });
    }
}
