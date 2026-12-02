using System.Net;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>Las pantallas de cargas a través del portal real: permisos, aislamiento y cuenta suspendida.</summary>
[Collection(DatabaseCollection.Name)]
public class UploadPageTests : UploadTestBase, IClassFixture<PortalApp>
{
    private readonly PortalApp _app;

    public UploadPageTests(PortalApp app) => _app = app;

    private async Task<PortalBrowser> SignedInAsync(string email, int? tenantId = null)
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(email);
        if (tenantId is not null) await browser.SelectTenantAsync(tenantId.Value);
        return browser;
    }

    private static int IdFrom(string path) => int.Parse(path.TrimEnd('/').Split('/').Last());

    [Fact]
    public async Task Ana_sube_la_plantilla_la_revisa_y_la_confirma()
    {
        var ana = await SignedInAsync(TestDb.Ana);

        var upload = await ana.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST reservas.csv", TestFiles.TemplateCsv(Sample));

        Assert.Equal(HttpStatusCode.Redirect, upload.StatusCode);
        var confirmPath = upload.LocationPath();
        Assert.StartsWith("/Cargas/Confirmar/", confirmPath);
        var confirm = await ana.GetHtmlAsync(confirmPath);
        Assert.Contains("TEST-1", confirm);
        Assert.Contains("Plantilla FL", confirm);

        var confirmed = await ana.PostAsync(confirmPath + "?handler=Confirm", confirmPath);
        Assert.Equal(HttpStatusCode.Redirect, confirmed.StatusCode);
        var detail = await ana.GetHtmlAsync(confirmed.LocationPath());
        Assert.Contains("Procesando", detail);
        Assert.Contains("http-equiv=\"refresh\"", detail);
        Assert.Equal("validating", await StatusAsync(IdFrom(confirmPath)));
    }

    [Fact]
    public async Task Ana_define_el_formato_de_un_archivo_nuevo_desde_la_pantalla()
    {
        var ana = await SignedInAsync(TestDb.Ana);
        var upload = await ana.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST propio.csv", TestFiles.CustomCsv(Sample));
        var mapPath = upload.LocationPath();
        Assert.StartsWith("/Cargas/Mapeo/", mapPath);

        var page = await ana.GetHtmlAsync(mapPath);
        Assert.Contains("No se importan:", page);
        Assert.Contains("Email del huésped", page);

        var saved = await ana.PostAsync(mapPath + "?handler=Save", mapPath,
            ("Form.Columns[source_reservation_id]", "Código de reserva"),
            ("Form.Columns[source_unit_ref]", "Unidad"),
            ("Form.Columns[status]", "Estado"),
            ("Form.Columns[check_in]", "Check in"),
            ("Form.Columns[check_out]", "Check out"),
            ("Form.Columns[currency]", "Moneda"),
            ("Form.Columns[total_amount]", "Total"),
            ("Form.DateFormat", "dmy"),
            ("Form.DecimalSeparator", ","),
            ("Form.DefaultSource", "airbnb"),
            ("Form.StatusValues[0]", "Confirmada"),
            ("Form.StatusCodes[0]", "confirmed"),
            ("Form.SaveMode", "new"),
            ("Form.NewName", "TEST Formato propio"));

        Assert.Equal(HttpStatusCode.Redirect, saved.StatusCode);
        Assert.StartsWith("/Cargas/Confirmar/", saved.LocationPath());
        Assert.Equal("requires_confirmation", await StatusAsync(IdFrom(mapPath)));
    }

    [Fact]
    public async Task Guardar_un_formato_sin_numero_de_reserva_muestra_el_motivo_y_no_avanza()
    {
        var ana = await SignedInAsync(TestDb.Ana);
        var upload = await ana.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST propio.csv", TestFiles.CustomCsv(Sample));
        var mapPath = upload.LocationPath();

        var saved = await ana.PostAsync(mapPath + "?handler=Save", mapPath,
            ("Form.Columns[source_unit_ref]", "Unidad"), ("Form.Columns[status]", "Estado"),
            ("Form.Columns[check_in]", "Check in"), ("Form.Columns[check_out]", "Check out"),
            ("Form.Columns[total_amount]", "Total"), ("Form.Columns[currency]", "Moneda"),
            ("Form.SaveMode", "new"), ("Form.NewName", "TEST Formato propio"));

        Assert.Equal(HttpStatusCode.OK, saved.StatusCode);
        Assert.Contains("Sin ese dato no podemos evitar duplicados", WebUtility.HtmlDecode(await saved.Content.ReadAsStringAsync()));
        Assert.Equal("requires_mapping", await StatusAsync(IdFrom(mapPath)));
    }

    [Fact]
    public async Task Una_carga_de_otro_cliente_es_404_en_todas_sus_pantallas()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var bruno = await SignedInAsync(TestDb.Bruno);

        Assert.Equal(HttpStatusCode.NotFound, (await bruno.GetAsync($"/Cargas/Detalle/{created.UploadId}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bruno.GetAsync($"/Cargas/Confirmar/{created.UploadId}")).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bruno.GetAsync($"/Cargas/Mapeo/{created.UploadId}")).StatusCode);
        var cancel = await bruno.PostAsync($"/Cargas/Detalle/{created.UploadId}?handler=Cancel", "/Cargas");
        Assert.Equal(HttpStatusCode.NotFound, cancel.StatusCode);
        Assert.DoesNotContain("TEST reservas.csv", await bruno.GetHtmlAsync("/Cargas"));
        Assert.Equal("requires_mapping", await StatusAsync(created.UploadId));
    }

    [Fact]
    public async Task Un_miembro_sube_un_formato_nuevo_y_queda_esperando_a_un_administrador()
    {
        var carla = await SignedInAsync(TestDb.Carla, A);

        var upload = await carla.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST propio.csv", TestFiles.CustomCsv(Sample));

        Assert.StartsWith("/Cargas/Detalle/", upload.LocationPath());
        var detail = await carla.GetHtmlAsync(upload.LocationPath());
        Assert.Contains("Un administrador de tu cuenta tiene que definirlo", detail);
        var map = await carla.GetAsync("/Cargas/Mapeo/" + IdFrom(upload.LocationPath()));
        Assert.Equal(HttpStatusCode.Redirect, map.StatusCode);
        Assert.StartsWith("/Cuenta/SinPermiso", map.LocationPath());
        Assert.DoesNotContain("Formatos guardados", await carla.GetHtmlAsync("/Cargas"));
    }

    [Fact]
    public async Task Con_la_cuenta_suspendida_no_se_sube_ni_se_confirma_pero_se_ve_la_lista()
    {
        var created = await UploadAsync(AnaInA, TestFiles.TemplateCsv(Sample));
        await TestDb.OwnerExecuteAsync("UPDATE ops.subscription SET status_code = 'suspended' WHERE tenant_id = @a;", new { a = A });
        var ana = await SignedInAsync(TestDb.Ana);

        var list = await ana.GetHtmlAsync("/Cargas");
        var upload = await ana.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST otra.csv", TestFiles.TemplateCsv(Sample));
        var confirm = await ana.PostAsync($"/Cargas/Confirmar/{created.UploadId}?handler=Confirm", "/Cargas");
        var cancel = await ana.PostAsync($"/Cargas/Detalle/{created.UploadId}?handler=Cancel", "/Cargas");

        Assert.Contains("TEST reservas.csv", list);
        Assert.StartsWith("/Cuenta/SoloLectura", upload.LocationPath());
        Assert.StartsWith("/Cuenta/SoloLectura", confirm.LocationPath());
        Assert.StartsWith("/Cuenta/SoloLectura", cancel.LocationPath());
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.upload_batch WHERE file_name = N'TEST otra.csv';"));
        Assert.Equal("requires_confirmation", await StatusAsync(created.UploadId));
    }

    [Fact]
    public async Task Un_xls_se_rechaza_con_un_mensaje_que_dice_que_hacer()
    {
        var ana = await SignedInAsync(TestDb.Ana);

        var upload = await ana.PostFileAsync("/Cargas", "/Cargas", "archivo", "TEST viejo.xls", [1, 2, 3]);

        Assert.Equal("/Cargas", upload.LocationPath());
        Assert.Contains("Guardar como", await ana.GetHtmlAsync("/Cargas"));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.upload_batch WHERE file_name = N'TEST viejo.xls';"));
    }

    [Fact]
    public async Task La_plantilla_se_descarga_como_xlsx()
    {
        var carla = await SignedInAsync(TestDb.Carla, A);

        var response = await carla.GetAsync("/Cargas/Plantilla");

        Assert.Equal(HttpStatusCode.OK, response.StatusCode);
        Assert.Equal("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", response.Content.Headers.ContentType?.MediaType);
        Assert.True((await response.Content.ReadAsByteArrayAsync()).Length > 1000);
    }

    [Fact]
    public async Task Un_miembro_no_ve_la_pagina_de_formatos_guardados()
    {
        var carla = await SignedInAsync(TestDb.Carla, A);
        var response = await carla.GetAsync("/Configuracion/Mapeos");
        Assert.StartsWith("/Cuenta/SinPermiso", response.LocationPath());

        var ana = await SignedInAsync(TestDb.Ana);
        Assert.Contains("Export Airbnb", await ana.GetHtmlAsync("/Configuracion/Mapeos"));
    }
}
