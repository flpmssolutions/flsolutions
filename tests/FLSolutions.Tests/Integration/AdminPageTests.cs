using System.Net;
using FLSolutions.Core.Admin;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>La administración interna a través del portal real: acceso, alta, suspensión y nada de borrar.</summary>
[Collection(DatabaseCollection.Name)]
public class AdminPageTests : AdminTestBase, IClassFixture<PortalApp>
{
    private readonly PortalApp _app;

    public AdminPageTests(PortalApp app) => _app = app;

    private async Task<PortalBrowser> SignedInAsync(string email, PortalApp? app = null)
    {
        var browser = (app ?? _app).NewBrowser();
        await browser.SignInAsync(email);
        return browser;
    }

    [Fact]
    public async Task Soporte_entra_directo_a_la_administracion_sin_ser_miembro_de_ningun_cliente()
    {
        var browser = (_app).NewBrowser();
        var signIn = await browser.SignInAsync(TestDb.Soporte);

        Assert.Equal("/Admin", signIn.LocationPath());
        var html = await browser.GetHtmlAsync("/Admin");
        Assert.Contains(TestDb.TenantA, html);
        Assert.Contains(TestDb.TenantB, html);
        Assert.Contains("Administración", html);
    }

    [Fact]
    public async Task Una_administradora_de_cliente_no_entra_ni_envia_formularios_de_la_administracion()
    {
        var ana = await SignedInAsync(TestDb.Ana);

        var page = await ana.GetAsync("/Admin");
        var post = await ana.PostAsync($"/Admin/Cliente/{B}?handler=Subscription", "/",
            ("status", SubscriptionStatuses.Suspended), ("planId", PilotPlanId.ToString()), ("contractedUnits", "2"));

        Assert.StartsWith("/Cuenta/SinPermiso", page.LocationPath());
        Assert.StartsWith("/Cuenta/SinPermiso", post.LocationPath());
        Assert.Equal("trial", await TestDb.OwnerScalarAsync<string>("SELECT status_code FROM ops.subscription WHERE tenant_id = @b;", new { b = B }));
        Assert.DoesNotContain(">Administración<", await ana.GetHtmlAsync("/"));
    }

    [Fact]
    public async Task Con_la_lista_vacia_nadie_entra()
    {
        await using var noAdmins = new PortalApp { ExtraConfiguration = new() { ["Admin:Emails:0"] = "" } };
        var browser = await SignedInAsync(TestDb.Soporte, noAdmins);

        var page = await browser.GetAsync("/Admin");

        Assert.StartsWith("/Cuenta/SinPermiso", page.LocationPath());
    }

    [Fact]
    public async Task El_alta_desde_el_formulario_deja_entrar_al_administrador_invitado_a_su_cliente()
    {
        var soporte = await SignedInAsync(TestDb.Soporte);

        var created = await soporte.PostAsync("/Admin/Cliente/Nuevo", "/Admin/Cliente/Nuevo",
            ("Name", "TEST Hostería del Valle"), ("CountryCode", "AR"), ("BaseCurrency", "ARS"),
            ("ReportCurrency1", "ARS"), ("ReportCurrency2", "USD"), ("PlanId", PilotPlanId.ToString()),
            ("Status", "trial"), ("TrialEndsOn", "2027-02-28"), ("ContractedUnits", "4"),
            ("AdminEmail", "valle@prueba.invalid"), ("AdminName", "Dueño Valle"));

        Assert.Equal(HttpStatusCode.Redirect, created.StatusCode);
        Assert.StartsWith("/Admin/Cliente/", created.LocationPath());
        var detail = await soporte.GetHtmlAsync(created.LocationPath());
        Assert.Contains("TEST Hostería del Valle", detail);
        Assert.Contains("valle@prueba.invalid", detail);
        Assert.Contains("invitación pendiente", detail);

        var invited = await SignedInAsync("valle@prueba.invalid");
        Assert.Contains("TEST Hostería del Valle", await invited.GetHtmlAsync("/"));
    }

    [Fact]
    public async Task Un_alta_invalida_vuelve_al_formulario_con_el_motivo()
    {
        var soporte = await SignedInAsync(TestDb.Soporte);

        var response = await soporte.PostAsync("/Admin/Cliente/Nuevo", "/Admin/Cliente/Nuevo",
            ("Name", "TEST Sin email"), ("CountryCode", "AR"), ("BaseCurrency", "ARS"), ("ReportCurrency1", "ARS"),
            ("ReportCurrency2", "USD"), ("PlanId", PilotPlanId.ToString()), ("Status", "active"), ("AdminEmail", "no-es-email"));

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Contains("no es válido", WebUtility.HtmlDecode(await response.Content.ReadAsStringAsync()));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.tenant WHERE name = N'TEST Sin email';"));
    }

    [Fact]
    public async Task Suspender_desde_la_pantalla_pone_al_cliente_en_solo_lectura()
    {
        var soporte = await SignedInAsync(TestDb.Soporte);
        var trialEnd = await TestDb.OwnerScalarAsync<DateTime>("SELECT trial_ends_on FROM ops.subscription WHERE tenant_id = @b;", new { b = B });

        var saved = await soporte.PostAsync($"/Admin/Cliente/{B}?handler=Subscription", $"/Admin/Cliente/{B}",
            ("status", SubscriptionStatuses.Suspended), ("planId", PilotPlanId.ToString()), ("contractedUnits", "2"),
            ("trialEndsOn", trialEnd.ToString("yyyy-MM-dd")), ("notes", "Falta el pago de noviembre"));

        Assert.Equal($"/Admin/Cliente/{B}", saved.LocationPath());
        Assert.Contains("solo lectura", await soporte.GetHtmlAsync(saved.LocationPath()));
        var bruno = await SignedInAsync(TestDb.Bruno);
        var blocked = await bruno.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST reservas.csv", [1, 2, 3]);
        Assert.StartsWith("/Cuenta/SoloLectura", blocked.LocationPath());
    }

    [Fact]
    public async Task Ninguna_pantalla_ofrece_borrar()
    {
        var soporte = await SignedInAsync(TestDb.Soporte);

        foreach (var page in new[] { "/Admin", $"/Admin/Cliente/{A}", "/Admin/Cliente/Nuevo", "/Admin/Planes", "/Admin/Ajustes" })
        {
            var html = await soporte.GetHtmlAsync(page);
            // Ningún botón ni acción de borrado (el texto "no se puede borrar" del historial sí puede aparecer).
            Assert.DoesNotMatch(@"(?is)<button[^>]*>[^<]*(borrar|eliminar)", html);
            Assert.DoesNotMatch(@"(?i)handler=(delete|remove|borrar|eliminar)", html);
        }
    }

    [Fact]
    public async Task Los_ajustes_muestran_el_umbral_de_privacidad_sin_campo_editable()
    {
        var soporte = await SignedInAsync(TestDb.Soporte);

        var html = await soporte.GetHtmlAsync("/Admin/Ajustes");

        Assert.Contains("Umbral de agregación de huéspedes", html);
        Assert.DoesNotContain("id=\"setting-guest_min_group_size\"", html);
        Assert.Contains("id=\"setting-powerbi_report_url\"", html);
    }
}
