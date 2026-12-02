using FLSolutions.Core.Home;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace FLSolutions.Portal.Pages;

/// <summary>
/// Inicio: números clave en tarjetas, alertas de calidad de datos, último resumen y botón al tablero.
/// No tiene gráficos a propósito: los gráficos están en Power BI.
/// </summary>
public class IndexModel(RequestContext ctx, IHomeService home) : PageModel
{
    [BindProperty(SupportsGet = true, Name = "propiedad")]
    public int? PropertyId { get; set; }

    public HomeData Data { get; private set; } = null!;
    public KpiSection MonthToDate { get; private set; } = null!;
    public KpiSection LastClosedMonth { get; private set; } = null!;
    public string Currency { get; private set; } = "";
    public string FirstName { get; private set; } = "";

    public async Task OnGetAsync(CancellationToken ct)
    {
        var tenant = ctx.Tenant!;
        Currency = tenant.ReportCurrency1;
        FirstName = ctx.User!.DisplayName.Split(' ', StringSplitOptions.RemoveEmptyEntries).FirstOrDefault() ?? "";

        Data = await home.GetAsync(ctx.Scope, PropertyId, ct);
        PropertyId = Data.SelectedPropertyId;
        MonthToDate = HomeCards.Build("Mes en curso", Data.Kpis.MonthToDate, Currency);
        LastClosedMonth = HomeCards.Build("Último mes cerrado", Data.Kpis.LastClosedMonth, Currency);
    }
}
