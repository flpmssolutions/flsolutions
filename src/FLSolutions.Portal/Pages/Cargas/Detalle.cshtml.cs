using FLSolutions.Core.Imports;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Cargas;

public class DetalleModel(RequestContext ctx, IUploadService uploads) : PortalPage(ctx)
{
    /// <summary>Cada cuántos segundos se recarga sola la página mientras la carga se procesa.</summary>
    public const int RefreshSeconds = 5;

    [BindProperty(SupportsGet = true)]
    public int Id { get; set; }

    public UploadDetail Upload { get; private set; } = null!;
    public IReadOnlyList<UploadRowError> Errors { get; private set; } = [];

    /// <summary>Cancela quien subió la carga o un administrador, y solo antes de procesarla.</summary>
    public bool CanCancelHere => Upload.CanCancel && (Tenant.IsAdmin || Upload.UploadedByUserId == Scope.UserAccountId);

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        // Una carga de otro cliente no existe para este: el RLS no la devuelve.
        var upload = await uploads.GetAsync(Scope, Id, ct);
        if (upload is null) return NotFound();

        Upload = upload;
        Errors = await uploads.ListErrorsAsync(Scope, Id, ct);
        return Page();
    }

    public async Task<IActionResult> OnPostCancelAsync(CancellationToken ct)
    {
        var result = await uploads.CancelAsync(Scope, Tenant.IsAdmin, Id, ct);
        if (!result.Ok && result.Error == UploadService.NotFoundMessage) return NotFound();
        Flash(result, "Carga cancelada. No se procesó nada.");
        return RedirectToPage(new { id = Id });
    }

    /// <summary>Nombre que ve el cliente para la columna de un error.</summary>
    public static string ColumnLabel(string? column)
        => column is null ? "" : CanonicalFields.All.FirstOrDefault(f => f.Key == column)?.Label ?? column;
}
