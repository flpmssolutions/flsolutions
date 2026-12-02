using FLSolutions.Core.Common;
using FLSolutions.Core.Tenancy;
using Microsoft.AspNetCore.Mvc.RazorPages;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>
/// Base de las páginas con formularios. Cada formulario termina en una redirección (así recargar no repite
/// el envío) y el resultado viaja como aviso en <c>TempData</c>, que el layout muestra arriba de la página.
/// </summary>
public abstract class PortalPage(RequestContext ctx) : PageModel
{
    public const string OkKey = "Aviso.Ok";
    public const string ErrorKey = "Aviso.Error";

    protected RequestContext Ctx { get; } = ctx;
    protected TenantScope Scope => Ctx.Scope;
    public TenantAccess Tenant => Ctx.Tenant!;

    protected void Flash(OpResult result, string okMessage)
    {
        if (result.Ok) TempData[OkKey] = okMessage;
        else TempData[ErrorKey] = result.Error;
    }

    protected void Flash<T>(OpResult<T> result, string okMessage)
    {
        if (result.Ok) TempData[OkKey] = okMessage;
        else TempData[ErrorKey] = result.Error;
    }
}
