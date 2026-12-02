using FLSolutions.Core.Imports;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace FLSolutions.Portal.Pages.Cargas;

/// <summary>La plantilla de FL para descargar: encabezados, una fila de ejemplo e instrucciones.</summary>
public class PlantillaModel : PageModel
{
    public IActionResult OnGet()
        => File(FlTemplate.BuildWorkbook(), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", FlTemplate.FileName);
}
