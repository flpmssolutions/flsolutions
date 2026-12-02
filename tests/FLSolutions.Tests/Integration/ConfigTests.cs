using System.Net;
using FLSolutions.Core.Config;
using FLSolutions.Core.Tenancy;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>Base de los tests de configuración: cada test arranca y termina con los datos del seed.</summary>
public abstract class ConfigTestBase : IAsyncLifetime
{
    protected int A, B, AnaId, BrunoId, CarlaId;
    protected TenantScope AnaInA => new(AnaId, A);
    protected TenantScope BrunoInB => new(BrunoId, B);
    protected TenantScope CarlaInA => new(CarlaId, A);

    public async Task InitializeAsync()
    {
        await TestDb.ResetAsync();
        A = await TestDb.TenantIdAsync(TestDb.TenantA);
        B = await TestDb.TenantIdAsync(TestDb.TenantB);
        AnaId = await TestDb.UserIdAsync(TestDb.Ana);
        BrunoId = await TestDb.UserIdAsync(TestDb.Bruno);
        CarlaId = await TestDb.UserIdAsync(TestDb.Carla);
    }

    public Task DisposeAsync() => TestDb.ResetAsync();

    protected static Task<int> PropertyIdAsync(string name)
        => TestDb.OwnerScalarAsync<int>("SELECT property_id FROM ops.property WHERE name = @name;", new { name });

    protected static Task<int> UnitIdAsync(string name)
        => TestDb.OwnerScalarAsync<int>("SELECT unit_id FROM ops.unit WHERE name = @name;", new { name });

    protected static Task<int> CountAsync(string sql, object? parameters = null) => TestDb.OwnerScalarAsync<int>(sql, parameters);

    protected static PropertyInput NewProperty(string name, string currency = "ARS")
        => new(name, "Villa La Angostura", "AR", "Argentina Standard Time", currency, ExcludeOwnerBlock: true);
}

[Collection(DatabaseCollection.Name)]
public class PropertyServiceTests : ConfigTestBase
{
    private readonly IPropertyService _properties = new PropertyService(TestDb.Sessions());

    [Fact]
    public async Task Una_propiedad_nueva_queda_en_el_cliente_que_la_crea_y_auditada()
    {
        var result = await _properties.CreateAsync(AnaInA, NewProperty("TEST Casa Nueva"));

        Assert.True(result.Ok, result.Error);
        Assert.Contains(await _properties.ListAsync(AnaInA), p => p.Name == "TEST Casa Nueva");
        Assert.DoesNotContain(await _properties.ListAsync(BrunoInB), p => p.Name == "TEST Casa Nueva");
        Assert.Equal(A, await CountAsync("SELECT tenant_id FROM ops.property WHERE property_id = @id;", new { id = result.Value }));
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.audit_event WHERE action = 'property.created' AND resource_id = @id AND actor_user_account_id = @ana;",
            new { id = result.Value.ToString(), ana = AnaId }));
    }

    [Fact]
    public async Task Dos_propiedades_del_mismo_cliente_no_pueden_llamarse_igual()
    {
        var result = await _properties.CreateAsync(AnaInA, NewProperty("Cabañas del Lago"));

        Assert.False(result.Ok);
        Assert.Contains("ese nombre", result.Error);
    }

    [Theory]
    [InlineData("", "ARS", "Argentina Standard Time")]
    [InlineData("TEST Sin moneda", "XXX", "Argentina Standard Time")]
    [InlineData("TEST Sin zona", "ARS", "Zona Inventada")]
    public async Task Los_datos_fuera_de_las_listas_se_rechazan(string name, string currency, string timeZone)
    {
        var result = await _properties.CreateAsync(AnaInA, new PropertyInput(name, null, "AR", timeZone, currency, true));
        Assert.False(result.Ok);
    }

    [Fact]
    public async Task La_propiedad_de_otro_cliente_no_existe_para_Ana()
    {
        var lofts = await PropertyIdAsync("Lofts Palermo");

        Assert.Null(await _properties.GetAsync(AnaInA, lofts));
        var update = await _properties.UpdateAsync(AnaInA, lofts, NewProperty("TEST Robada", "USD"));
        var status = await _properties.SetStatusAsync(AnaInA, lofts, active: false);
        var unit = await _properties.AddUnitAsync(AnaInA, lofts, new UnitInput("TEST Intrusa", 2));

        Assert.False(update.Ok);
        Assert.False(status.Ok);
        Assert.False(unit.Ok);
        Assert.Equal(1, await CountAsync("SELECT COUNT(*) FROM ops.property WHERE name = N'Lofts Palermo' AND status_code = 'active';"));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'TEST Intrusa';"));
    }

    [Fact]
    public async Task Con_reservas_cargadas_la_moneda_y_la_zona_horaria_no_se_pueden_cambiar()
    {
        var cabanas = await PropertyIdAsync("Cabañas del Lago");
        var current = (await _properties.GetAsync(AnaInA, cabanas))!;
        Assert.True(current.HasReservations);

        var currency = await _properties.UpdateAsync(AnaInA, cabanas, new PropertyInput(current.Name, current.City, "AR", current.TimeZone, "USD", true));
        var zone = await _properties.UpdateAsync(AnaInA, cabanas, new PropertyInput(current.Name, current.City, "AR", "UTC", current.Currency, true));
        var city = await _properties.UpdateAsync(AnaInA, cabanas, new PropertyInput(current.Name, "Bariloche", "AR", current.TimeZone, current.Currency, true));

        Assert.False(currency.Ok);
        Assert.Contains("ya tiene reservas", currency.Error);
        Assert.False(zone.Ok);
        Assert.True(city.Ok, city.Error);
        Assert.Equal("ARS", (await _properties.GetAsync(AnaInA, cabanas))!.Currency);
    }

    [Fact]
    public async Task Cambiar_la_politica_de_ocupacion_deja_un_pedido_de_recalculo()
    {
        var cabanas = await PropertyIdAsync("Cabañas del Lago");
        var current = (await _properties.GetAsync(AnaInA, cabanas))!;

        var result = await _properties.UpdateAsync(AnaInA, cabanas,
            new PropertyInput(current.Name, current.City, current.CountryCode, current.TimeZone, current.Currency, ExcludeOwnerBlock: false));

        Assert.True(result.Ok, result.Error);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.recalc_request WHERE tenant_id = @a AND property_id = @cabanas AND reason = 'occupancy_policy' AND status_code = 'pending';",
            new { a = A, cabanas }));
    }

    [Fact]
    public async Task Con_todas_las_unidades_contratadas_en_uso_no_se_puede_agregar_otra()
    {
        var cabanas = await PropertyIdAsync("Cabañas del Lago");
        var usage = await _properties.GetUnitUsageAsync(AnaInA);
        Assert.Equal(new UnitUsage(3, 3), usage);

        var result = await _properties.AddUnitAsync(AnaInA, cabanas, new UnitInput("TEST Cabaña 4", 4));

        Assert.False(result.Ok);
        Assert.Contains("Tu plan incluye 3 unidades", result.Error);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'TEST Cabaña 4';"));
    }

    [Fact]
    public async Task Desactivar_una_unidad_libera_un_lugar_y_reactivarla_vuelve_a_contar()
    {
        var cabanas = await PropertyIdAsync("Cabañas del Lago");
        var cabana3 = await UnitIdAsync("Cabaña 3");

        Assert.True((await _properties.SetUnitStatusAsync(AnaInA, cabana3, active: false)).Ok);
        var added = await _properties.AddUnitAsync(AnaInA, cabanas, new UnitInput("TEST Cabaña 4", 4));
        var reactivated = await _properties.SetUnitStatusAsync(AnaInA, cabana3, active: true);

        Assert.True(added.Ok, added.Error);
        Assert.False(reactivated.Ok);
        Assert.Contains("Tu plan incluye", reactivated.Error);
        // La unidad desactivada conserva su historia: no se borró nada.
        Assert.True(await CountAsync("SELECT COUNT(*) FROM analytics.reservation WHERE unit_id = @cabana3;", new { cabana3 }) > 0);
        Assert.Equal(2, await CountAsync(
            "SELECT COUNT(*) FROM ops.recalc_request WHERE tenant_id = @a AND reason IN ('unit_status', 'unit_created');", new { a = A }));
    }

    [Fact]
    public async Task Ana_no_puede_tocar_una_unidad_de_otro_cliente()
    {
        var loft = await UnitIdAsync("Loft 101");

        var rename = await _properties.UpdateUnitAsync(AnaInA, loft, new UnitInput("TEST Renombrada", 2));
        var status = await _properties.SetUnitStatusAsync(AnaInA, loft, active: false);
        var link = await _properties.LinkListingAsync(AnaInA, loft, "airbnb", "TEST Anuncio ajeno");

        Assert.False(rename.Ok);
        Assert.False(status.Ok);
        Assert.False(link.Ok);
        Assert.Equal(1, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'Loft 101' AND status_code = 'active';"));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit_source_ref WHERE source_unit_ref = N'TEST Anuncio ajeno';"));
    }

    [Fact]
    public async Task Un_anuncio_se_vincula_a_una_unidad_y_si_ya_estaba_vinculado_se_mueve()
    {
        var cabanas = await PropertyIdAsync("Cabañas del Lago");
        var cabana1 = await UnitIdAsync("Cabaña 1");
        var cabana3 = await UnitIdAsync("Cabaña 3");

        Assert.True((await _properties.LinkListingAsync(AnaInA, cabana3, "booking", "  TEST Refugio en el bosque ")).Ok);
        Assert.True((await _properties.LinkListingAsync(AnaInA, cabana1, "booking", "TEST Refugio en el bosque")).Ok);

        var listing = Assert.Single(await _properties.ListListingsAsync(AnaInA, cabanas), l => l.SourceUnitRef == "TEST Refugio en el bosque");
        Assert.Equal(cabana1, listing.UnitId);
        Assert.Equal("Booking.com", listing.SourceName);
    }
}

[Collection(DatabaseCollection.Name)]
public class UserServiceTests : ConfigTestBase
{
    private readonly IUserService _users = new UserService(TestDb.Sessions());

    [Fact]
    public async Task Un_invitado_aparece_como_pendiente_hasta_su_primer_ingreso()
    {
        var result = await _users.InviteAsync(AnaInA, "Socio@Prueba.Invalid", "Socio", "member");

        Assert.True(result.Ok, result.Error);
        var member = Assert.Single(await _users.ListAsync(AnaInA), m => m.Email == "socio@prueba.invalid");
        Assert.True(member.IsPending);
        Assert.False(member.IsAdmin);
        Assert.DoesNotContain(await _users.ListAsync(BrunoInB), m => m.Email == "socio@prueba.invalid");

        var access = new TenantAccessService(TestDb.Sessions());
        await access.RecordLoginAsync(member.UserAccountId);
        Assert.False((await _users.ListAsync(AnaInA)).Single(m => m.Email == "socio@prueba.invalid").IsPending);
    }

    [Fact]
    public async Task Invitar_dos_veces_al_mismo_email_no_lo_duplica()
    {
        await _users.InviteAsync(AnaInA, "socio@prueba.invalid", null, "member");
        var again = await _users.InviteAsync(AnaInA, "socio@prueba.invalid", null, "admin");

        Assert.False(again.Ok);
        Assert.Contains("ya es parte de la cuenta", again.Error);
        Assert.Equal(1, await CountAsync("SELECT COUNT(*) FROM ops.user_account WHERE email = N'socio@prueba.invalid';"));
    }

    [Theory]
    [InlineData("sin-arroba")]
    [InlineData("")]
    [InlineData("dos palabras@prueba.invalid")]
    public async Task Un_email_mal_escrito_no_se_invita(string email)
        => Assert.False((await _users.InviteAsync(AnaInA, email, null, "member")).Ok);

    [Fact]
    public async Task Un_miembro_no_puede_invitar_aunque_llame_al_servicio()
    {
        var result = await _users.InviteAsync(CarlaInA, "colado@prueba.invalid", null, "admin");

        Assert.False(result.Ok);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.user_account WHERE email = N'colado@prueba.invalid';"));
    }

    [Fact]
    public async Task No_se_puede_dejar_la_cuenta_sin_ningun_administrador()
    {
        var demote = await _users.ChangeRoleAsync(AnaInA, AnaId, "member");
        var disable = await _users.SetStatusAsync(AnaInA, AnaId, active: false);

        Assert.False(demote.Ok);
        Assert.Contains("único administrador", demote.Error);
        Assert.False(disable.Ok);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @a AND user_account_id = @ana AND role_code = 'admin' AND status_code = 'active';",
            new { a = A, ana = AnaId }));
    }

    [Fact]
    public async Task Con_otro_administrador_activo_el_primero_si_puede_dejar_de_serlo_y_queda_auditado()
    {
        // La auditoría no se borra nunca (ni en los tests): se cuentan solo los eventos de este test.
        var lastAudit = await TestDb.OwnerScalarAsync<long>("SELECT ISNULL(MAX(audit_event_id), 0) FROM ops.audit_event;");
        Assert.True((await _users.ChangeRoleAsync(AnaInA, CarlaId, "admin")).Ok);

        var demote = await _users.ChangeRoleAsync(AnaInA, AnaId, "member");

        Assert.True(demote.Ok, demote.Error);
        Assert.Equal(2, await CountAsync(
            "SELECT COUNT(*) FROM ops.audit_event WHERE audit_event_id > @lastAudit AND tenant_id = @a AND action = 'membership.role_changed' AND actor_user_account_id = @ana;",
            new { lastAudit, a = A, ana = AnaId }));
        // Ahora Carla es la única administradora: tampoco se la puede deshabilitar.
        Assert.False((await _users.SetStatusAsync(CarlaInA, CarlaId, active: false)).Ok);
    }

    [Fact]
    public async Task Un_administrador_deshabilitado_no_cuenta_como_administrador_activo()
    {
        await _users.ChangeRoleAsync(AnaInA, CarlaId, "admin");
        await _users.SetStatusAsync(AnaInA, CarlaId, active: false);

        Assert.False((await _users.ChangeRoleAsync(AnaInA, AnaId, "member")).Ok);
    }

    [Fact]
    public async Task Ana_no_puede_cambiar_el_rol_de_un_usuario_que_no_es_de_su_cuenta()
    {
        var result = await _users.ChangeRoleAsync(AnaInA, BrunoId, "member");

        Assert.False(result.Ok);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @b AND user_account_id = @bruno AND role_code = 'admin';",
            new { b = B, bruno = BrunoId }));
    }

    [Fact]
    public async Task Deshabilitar_a_un_usuario_le_quita_el_acceso_y_lo_saca_del_tablero()
    {
        var result = await _users.SetStatusAsync(AnaInA, CarlaId, active: false);

        Assert.True(result.Ok, result.Error);
        Assert.Null(await new TenantAccessService(TestDb.Sessions()).GetAsync(CarlaId, A));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM bi.user_tenant WHERE email = @carla AND tenant_id = @a;", new { carla = TestDb.Carla, a = A }));
        Assert.Equal(1, await CountAsync("SELECT COUNT(*) FROM bi.user_tenant WHERE email = @carla AND tenant_id = @b;", new { carla = TestDb.Carla, b = B }));
    }
}

[Collection(DatabaseCollection.Name)]
public class PreferencesServiceTests : ConfigTestBase
{
    private readonly IPreferencesService _preferences = new PreferencesService(TestDb.Sessions());

    [Fact]
    public async Task La_frecuencia_del_resumen_se_guarda_por_usuario_y_por_cliente()
    {
        Assert.Equal("weekly", (await _preferences.GetAsync(CarlaInA)).SummaryFrequency);

        Assert.True((await _preferences.SaveAsync(CarlaInA, "monthly", true)).Ok);
        Assert.True((await _preferences.SaveAsync(CarlaInA, "none", true)).Ok);

        var saved = await _preferences.GetAsync(CarlaInA);
        Assert.Equal("none", saved.SummaryFrequency);
        Assert.False(saved.IsEmailEnabled);
        Assert.Equal("weekly", (await _preferences.GetAsync(new TenantScope(CarlaId, B))).SummaryFrequency);
        Assert.False((await _preferences.SaveAsync(CarlaInA, "cada hora", true)).Ok);
    }

    [Fact]
    public async Task Las_monedas_de_la_cuenta_tienen_que_ser_distintas_y_de_la_lista()
    {
        Assert.False((await _preferences.SaveCurrenciesAsync(AnaInA, "ARS", "ARS")).Ok);
        Assert.False((await _preferences.SaveCurrenciesAsync(AnaInA, "ARS", "ZZZ")).Ok);

        Assert.True((await _preferences.SaveCurrenciesAsync(AnaInA, "USD", "ARS")).Ok);

        var access = await new TenantAccessService(TestDb.Sessions()).GetAsync(AnaId, A);
        Assert.Equal("USD", access!.ReportCurrency1);
        Assert.Equal("ARS", (await new TenantAccessService(TestDb.Sessions()).GetAsync(BrunoId, B))!.ReportCurrency1);
    }
}

/// <summary>Las pantallas de configuración a través del portal: permisos por rol, aislamiento y solo lectura.</summary>
[Collection(DatabaseCollection.Name)]
public class ConfigPagesTests : ConfigTestBase, IClassFixture<PortalApp>
{
    private readonly PortalApp _app;

    public ConfigPagesTests(PortalApp app) => _app = app;

    private async Task<PortalBrowser> BrowserAsync(string email, int? tenantId = null)
    {
        var browser = _app.NewBrowser();
        await browser.SignInAsync(email);
        if (tenantId is not null) await browser.SelectTenantAsync(tenantId.Value);
        return browser;
    }

    [Fact]
    public async Task Un_miembro_no_entra_a_la_configuracion_ni_ve_el_menu()
    {
        var carla = await BrowserAsync(TestDb.Carla, A);

        Assert.DoesNotContain("/Configuracion", await carla.GetHtmlAsync("/"));
        foreach (var url in new[] { "/Configuracion", "/Configuracion/Usuarios", $"/Configuracion/Propiedad/{await PropertyIdAsync("Cabañas del Lago")}" })
        {
            var response = await carla.GetAsync(url);
            Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
            Assert.StartsWith("/Cuenta/SinPermiso", response.LocationPath());
        }
    }

    [Fact]
    public async Task Un_miembro_no_puede_invitar_ni_cambiar_las_monedas_enviando_el_formulario()
    {
        var carla = await BrowserAsync(TestDb.Carla, A);

        var invite = await carla.PostAsync("/Configuracion/Usuarios?handler=Invite", "/",
            ("email", "colado@prueba.invalid"), ("roleCode", "admin"));
        var currencies = await carla.PostAsync("/Preferencias?handler=Currencies", "/Preferencias", ("currency1", "USD"), ("currency2", "ARS"));

        Assert.StartsWith("/Cuenta/SinPermiso", invite.LocationPath());
        Assert.StartsWith("/Cuenta/SinPermiso", currencies.LocationPath());
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.user_account WHERE email = N'colado@prueba.invalid';"));
        Assert.Equal(1, await CountAsync("SELECT COUNT(*) FROM ops.tenant WHERE tenant_id = @a AND report_currency_1 = 'ARS';", new { a = A }));
    }

    [Fact]
    public async Task Un_miembro_si_puede_guardar_su_preferencia_de_resumen()
    {
        var carla = await BrowserAsync(TestDb.Carla, A);

        var response = await carla.PostAsync("/Preferencias?handler=Summary", "/Preferencias", ("summaryFrequency", "monthly"));

        Assert.Equal("/Preferencias", response.LocationPath());
        Assert.Contains("Preferencia guardada", await carla.GetHtmlAsync("/Preferencias"));
    }

    [Fact]
    public async Task Ana_ve_sus_propiedades_y_la_de_otro_cliente_no_existe()
    {
        var ana = await BrowserAsync(TestDb.Ana);

        var list = await ana.GetHtmlAsync("/Configuracion");
        Assert.Contains("Cabañas del Lago", list);
        Assert.Contains("3 unidades activas de 3 contratadas", list);
        Assert.DoesNotContain("Lofts Palermo", list);

        var detail = await ana.GetHtmlAsync($"/Configuracion/Propiedad/{await PropertyIdAsync("Cabañas del Lago")}");
        Assert.Contains("Cabaña 1", detail);
        Assert.Contains("Cabaña frente al lago con vista", detail);
        Assert.Contains("No se pueden cambiar porque la propiedad ya tiene reservas", detail);

        var other = await ana.GetAsync($"/Configuracion/Propiedad/{await PropertyIdAsync("Lofts Palermo")}");
        Assert.Equal(HttpStatusCode.NotFound, other.StatusCode);
    }

    [Fact]
    public async Task Ana_no_puede_agregar_una_unidad_a_la_propiedad_de_otro_cliente_por_el_formulario()
    {
        var ana = await BrowserAsync(TestDb.Ana);
        var lofts = await PropertyIdAsync("Lofts Palermo");
        await TestDb.OwnerExecuteAsync("UPDATE ops.subscription SET contracted_units = 10 WHERE tenant_id IN (@a, @b);", new { a = A, b = B });

        await ana.PostAsync($"/Configuracion/Propiedad/{lofts}?handler=AddUnit", "/Configuracion", ("name", "TEST Intrusa"), ("capacity", "2"));

        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'TEST Intrusa';"));
    }

    [Fact]
    public async Task Al_llegar_al_limite_el_formulario_explica_por_que_no_se_agrego_la_unidad()
    {
        var ana = await BrowserAsync(TestDb.Ana);
        var cabanas = await PropertyIdAsync("Cabañas del Lago");

        var response = await ana.PostAsync($"/Configuracion/Propiedad/{cabanas}?handler=AddUnit", "/Configuracion", ("name", "TEST Cabaña 4"), ("capacity", "4"));

        Assert.Equal(HttpStatusCode.Redirect, response.StatusCode);
        var html = await ana.GetHtmlAsync(response.LocationPath());
        Assert.Contains("Tu plan incluye 3 unidades", html);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'TEST Cabaña 4';"));
    }

    [Fact]
    public async Task Ana_crea_una_propiedad_con_su_unidad_desde_los_formularios()
    {
        await TestDb.OwnerExecuteAsync("UPDATE ops.subscription SET contracted_units = 5 WHERE tenant_id = @a;", new { a = A });
        var ana = await BrowserAsync(TestDb.Ana);

        var created = await ana.PostAsync("/Configuracion", "/Configuracion",
            ("name", "TEST Casa del Cerro"), ("city", "Bariloche"), ("countryCode", "AR"), ("timeZone", "Argentina Standard Time"), ("currency", "USD"));
        var detailUrl = created.LocationPath();
        Assert.StartsWith("/Configuracion/Propiedad/", detailUrl);

        await ana.PostAsync($"{detailUrl}?handler=AddUnit", detailUrl, ("name", "TEST Suite"), ("capacity", "2"));

        var html = await ana.GetHtmlAsync(detailUrl);
        Assert.Contains("TEST Casa del Cerro", html);
        Assert.Contains("TEST Suite", html);
        Assert.Contains("Unidad agregada", html);
        Assert.Equal(A, await CountAsync("SELECT tenant_id FROM ops.unit WHERE name = N'TEST Suite';"));
    }

    [Fact]
    public async Task Con_la_suscripcion_suspendida_no_se_puede_agregar_una_unidad()
    {
        await TestDb.OwnerExecuteAsync("UPDATE ops.subscription SET status_code = 'suspended', contracted_units = 10 WHERE tenant_id = @b;", new { b = B });
        var bruno = await BrowserAsync(TestDb.Bruno);
        var lofts = await PropertyIdAsync("Lofts Palermo");

        var response = await bruno.PostAsync($"/Configuracion/Propiedad/{lofts}?handler=AddUnit", "/Configuracion", ("name", "TEST Loft 103"), ("capacity", "2"));

        Assert.StartsWith("/Cuenta/SoloLectura", response.LocationPath());
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.unit WHERE name = N'TEST Loft 103';"));
        Assert.Contains("Lofts Palermo", await bruno.GetHtmlAsync("/Configuracion")); // sigue viendo todo
    }

    [Fact]
    public async Task El_unico_administrador_no_puede_deshabilitarse_desde_la_pantalla()
    {
        var ana = await BrowserAsync(TestDb.Ana);

        await ana.PostAsync("/Configuracion/Usuarios?handler=Status", "/Configuracion/Usuarios", ("userAccountId", AnaId.ToString()), ("active", "false"));

        var html = await ana.GetHtmlAsync("/Configuracion/Usuarios");
        Assert.Contains("único administrador activo", html);
        Assert.Contains("carla@multi.test", html);
        Assert.DoesNotContain("bruno@tenant-b.test", html);
    }
}
