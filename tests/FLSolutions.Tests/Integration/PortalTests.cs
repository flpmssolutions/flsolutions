using System.Net;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>El portal de punta a punta: ingreso, selección de cliente y aislamiento a través de las páginas.</summary>
[Collection(DatabaseCollection.Name)]
public class PortalTests : IClassFixture<PortalApp>
{
    private readonly PortalApp _app;

    public PortalTests(PortalApp app) => _app = app;

    [Fact]
    public async Task Sin_sesion_el_inicio_manda_a_ingresar()
    {
        var response = await _app.NewBrowser().GetAsync("/");

        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        Assert.StartsWith("/Cuenta/Ingresar", response.LocationPath());
    }

    [Fact]
    public async Task La_hoja_de_estilos_se_sirve_sin_sesion()
    {
        var response = await _app.NewBrowser().GetAsync("/css/site.css");
        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
    }

    [Fact]
    public async Task Ana_entra_directo_a_su_cliente_y_no_ve_nada_del_otro()
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Ana);

        var html = await browser.GetHtmlAsync("/");

        Assert.Contains(TestDb.TenantA, html);
        Assert.Contains("Hola, Ana", html);
        Assert.Contains("Ocupación", html);
        Assert.Contains("Montos en ARS", html);
        Assert.DoesNotContain("Lofts Palermo", html);
        Assert.DoesNotContain("<canvas", html);
        Assert.DoesNotContain("<svg", html);
    }

    [Fact]
    public async Task Ana_no_puede_cambiarse_al_cliente_de_Bruno_mandando_su_numero()
    {
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Ana);

        var response = await browser.SelectTenantAsync(b);

        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        Assert.StartsWith("/Cuenta/SinPermiso", response.LocationPath());
        var html = await browser.GetHtmlAsync("/");
        Assert.Contains(TestDb.TenantA, html);
        Assert.DoesNotContain("Lofts Palermo", html);
    }

    [Fact]
    public async Task Carla_elige_cliente_y_ve_solo_el_que_eligio()
    {
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Carla);

        var beforeChoosing = await browser.GetAsync("/");
        Assert.Equal("/Cuenta/Cliente", beforeChoosing.LocationPath());

        var selector = await browser.GetHtmlAsync("/Cuenta/Cliente");
        Assert.Contains(TestDb.TenantA, selector);
        Assert.Contains(TestDb.TenantB, selector);

        await browser.SelectTenantAsync(b);
        var html = await browser.GetHtmlAsync("/");
        Assert.Contains(TestDb.TenantB, html);
        Assert.Contains("Montos en ARS", html); // Moneda 1 del cliente, aunque la propiedad esté en USD
        Assert.DoesNotContain("Cabañas del Lago", html);
    }

    [Fact]
    public async Task Si_le_quitan_la_membresia_la_sesion_abierta_pierde_el_acceso_en_el_siguiente_pedido()
    {
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var carla = await TestDb.UserIdAsync(TestDb.Carla);
        const string setStatus = "UPDATE ops.tenant_membership SET status_code = @status WHERE user_account_id = @carla AND tenant_id = @b;";

        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Carla);
        await browser.SelectTenantAsync(b);
        await browser.GetHtmlAsync("/");

        await TestDb.OwnerExecuteAsync(setStatus, new { status = "inactive", carla, b });
        try
        {
            var response = await browser.GetAsync("/");
            Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
            Assert.Equal("/Cuenta/Cliente", response.LocationPath());

            var selector = await browser.GetHtmlAsync("/Cuenta/Cliente");
            Assert.DoesNotContain(TestDb.TenantB, selector);
        }
        finally
        {
            await TestDb.OwnerExecuteAsync(setStatus, new { status = "active", carla, b });
        }
    }

    [Fact]
    public async Task Un_cliente_suspendido_ve_el_aviso_y_el_servidor_rechaza_cualquier_escritura()
    {
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        const string setStatus = "UPDATE ops.subscription SET status_code = @status WHERE tenant_id = @b;";
        var original = await TestDb.OwnerScalarAsync<string>("SELECT status_code FROM ops.subscription WHERE tenant_id = @b;", new { b });

        await TestDb.OwnerExecuteAsync(setStatus, new { status = "suspended", b });
        try
        {
            var browser = _app.NewBrowser();
            await browser.SignInAsync(TestDb.Bruno);

            var html = await browser.GetHtmlAsync("/");
            Assert.Contains("Tu suscripción está suspendida", html);
            Assert.Contains("Ocupación", html); // sigue viendo sus datos

            var write = await browser.PostAsync("/", "/");
            Assert.Equal(HttpStatusCode.Redirect, write.StatusCode);
            Assert.StartsWith("/Cuenta/SoloLectura", write.LocationPath());

            // Salir sigue funcionando.
            var signOut = await browser.PostAsync("/Cuenta/Salir", "/");
            Assert.StartsWith("/Cuenta/Ingresar", signOut.LocationPath());
        }
        finally
        {
            await TestDb.OwnerExecuteAsync(setStatus, new { status = original, b });
        }
    }

    [Fact]
    public async Task Sin_URL_configurada_el_boton_del_tablero_esta_deshabilitado()
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Ana);

        var html = await browser.GetHtmlAsync("/");

        Assert.Contains("aria-disabled=\"true\"", html);
        Assert.Contains("Ver mi tablero completo", html);
    }

    [Fact]
    public async Task El_glosario_explica_cada_indicador_del_inicio()
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Ana);

        var html = await browser.GetHtmlAsync("/Glosario");

        foreach (var id in new[] { "ocupacion", "adr", "revpar", "ingresos", "reservas" })
            Assert.Contains($"id=\"{id}\"", html);
    }

    [Fact]
    public async Task Despues_de_salir_el_inicio_vuelve_a_pedir_ingreso()
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(TestDb.Ana);

        await browser.PostAsync("/Cuenta/Salir", "/");

        var response = await browser.GetAsync("/");
        Assert.StartsWith("/Cuenta/Ingresar", response.LocationPath());
    }
}

[Collection(DatabaseCollection.Name)]
public class ProductionLoginTests
{
    [Fact]
    public async Task Fuera_de_Development_el_ingreso_de_desarrollo_no_existe()
    {
        await using var app = new PortalApp { EnvironmentName = "Production" };
        var browser = app.NewBrowser();

        var page = await browser.GetHtmlAsync("/Cuenta/Ingresar");
        Assert.Contains("todavía no está habilitado", page);
        Assert.DoesNotContain(TestDb.Ana, page);

        var ana = await TestDb.UserIdAsync(TestDb.Ana);
        var response = await browser.Client.PostAsync("/Cuenta/Ingresar",
            new FormUrlEncodedContent(new Dictionary<string, string> { ["userAccountId"] = ana.ToString() }));

        Assert.NotEqual(HttpStatusCode.Redirect, response.StatusCode);
        var home = await browser.GetAsync("/");
        Assert.StartsWith("/Cuenta/Ingresar", home.LocationPath());
    }
}
