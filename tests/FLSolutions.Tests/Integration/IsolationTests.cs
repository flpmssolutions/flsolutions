using Dapper;
using FLSolutions.Core.Data;
using FLSolutions.Core.Home;
using FLSolutions.Core.Settings;
using FLSolutions.Core.Tenancy;
using FLSolutions.Tests.Support;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Options;

namespace FLSolutions.Tests.Integration;

/// <summary>Aislamiento entre clientes a nivel de conexión: lo que ve el portal según lo que hay en la sesión.</summary>
[Collection(DatabaseCollection.Name)]
public class DbSessionTests
{
    private readonly IDbSessionFactory _sessions = TestDb.Sessions();

    private static Task<IEnumerable<string>> PropertyNamesAsync(DbSession session)
        => session.Connection.QueryAsync<string>("SELECT name FROM ops.property ORDER BY name;");

    [Fact]
    public async Task Las_tres_identidades_de_dev_pasan_la_comprobacion_de_arranque()
    {
        await DbIdentityCheck.VerifyAsync(_sessions, DbRole.Portal, "app_portal");
        await DbIdentityCheck.VerifyAsync(_sessions, DbRole.Job, "app_job");
        await DbIdentityCheck.VerifyAsync(_sessions, DbRole.Admin, "platform_admin");
    }

    [Fact]
    public async Task Conectarse_como_dueno_de_la_base_no_pasa_la_comprobacion_de_arranque()
    {
        // Sin ExecuteAsUser, la conexión entra con el usuario de Windows de quien desarrolla (db_owner).
        var options = TestDb.Options();
        options.Portal.ExecuteAsUser = null;
        var sessions = new DbSessionFactory(Options.Create(options));

        var error = await Assert.ThrowsAsync<InvalidOperationException>(
            () => DbIdentityCheck.VerifyAsync(sessions, DbRole.Portal, "app_portal"));
        Assert.Contains("pasa por alto el RLS", error.Message);
    }

    [Fact]
    public async Task Sin_cliente_en_la_sesion_el_portal_no_ve_ninguna_propiedad()
    {
        await using var session = await _sessions.OpenAsync(DbRole.Portal, null, null);
        Assert.Empty(await PropertyNamesAsync(session));
    }

    [Fact]
    public async Task Con_un_cliente_en_la_sesion_solo_se_ven_sus_propiedades()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        await using var session = await _sessions.OpenTenantAsync(new TenantScope(ana, a));
        Assert.Equal(["Cabañas del Lago"], await PropertyNamesAsync(session));
    }

    [Fact]
    public async Task El_cliente_de_una_conexion_no_queda_pegado_en_la_siguiente()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);
        var bruno = await TestDb.UserIdAsync(TestDb.Bruno);

        // El pool reutiliza la misma conexión física: hay que comprobar que no arrastra el cliente anterior.
        for (var i = 0; i < 3; i++)
        {
            await using (var sessionA = await _sessions.OpenTenantAsync(new TenantScope(ana, a)))
                Assert.Equal(["Cabañas del Lago"], await PropertyNamesAsync(sessionA));

            await using (var none = await _sessions.OpenAsync(DbRole.Portal, null, null))
                Assert.Empty(await PropertyNamesAsync(none));

            await using (var sessionB = await _sessions.OpenTenantAsync(new TenantScope(bruno, b)))
                Assert.Equal(["Lofts Palermo"], await PropertyNamesAsync(sessionB));
        }
    }

    [Fact]
    public async Task El_cliente_de_la_sesion_no_se_puede_cambiar_despues_de_abrirla()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        await using var session = await _sessions.OpenTenantAsync(new TenantScope(ana, a));
        await Assert.ThrowsAsync<SqlException>(() => session.Connection.ExecuteAsync(
            "EXEC sys.sp_set_session_context @key = N'tenant_id', @value = @b;", new { b }));
        Assert.Equal(["Cabañas del Lago"], await PropertyNamesAsync(session));
    }

    [Fact]
    public async Task El_portal_no_puede_volver_a_la_identidad_de_Windows_con_un_REVERT()
    {
        await using var session = await _sessions.OpenAsync(DbRole.Portal, null, null);
        try
        {
            await session.Connection.ExecuteAsync("REVERT;");
        }
        catch (SqlException)
        {
            // Rechazado: también vale.
        }

        Assert.Equal("dev_portal", await session.Connection.ExecuteScalarAsync<string>("SELECT USER_NAME();"));
    }

    [Fact]
    public async Task El_portal_no_puede_ejecutar_el_proceso_de_cargas()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        await using var session = await _sessions.OpenTenantAsync(new TenantScope(ana, a));
        await Assert.ThrowsAsync<SqlException>(() => session.Connection.ExecuteAsync(
            "EXEC analytics.usp_kpi_refresh @from_date = '2026-01-01', @to_date = '2026-01-02';"));
    }
}

[Collection(DatabaseCollection.Name)]
public class TenantAccessTests
{
    private readonly ITenantAccessService _access = new TenantAccessService(TestDb.Sessions());

    [Fact]
    public async Task Ana_solo_tiene_acceso_a_su_cliente()
    {
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        var tenants = await _access.ListForUserAsync(ana);

        var only = Assert.Single(tenants);
        Assert.Equal(TestDb.TenantA, only.TenantName);
        Assert.True(only.IsAdmin);
        Assert.Equal("ARS", only.ReportCurrency1);
    }

    [Fact]
    public async Task Ana_no_tiene_acceso_al_cliente_de_Bruno()
    {
        var ana = await TestDb.UserIdAsync(TestDb.Ana);
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);

        Assert.Null(await _access.GetAsync(ana, b));
    }

    [Fact]
    public async Task Carla_pertenece_a_los_dos_clientes_como_miembro()
    {
        var carla = await TestDb.UserIdAsync(TestDb.Carla);

        var tenants = await _access.ListForUserAsync(carla);

        Assert.Equal([TestDb.TenantA, TestDb.TenantB], tenants.Select(t => t.TenantName));
        Assert.All(tenants, t => Assert.False(t.IsAdmin));
    }

    [Fact]
    public async Task Una_membresia_desactivada_deja_de_dar_acceso_enseguida()
    {
        var carla = await TestDb.UserIdAsync(TestDb.Carla);
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        const string setStatus = "UPDATE ops.tenant_membership SET status_code = @status WHERE user_account_id = @carla AND tenant_id = @b;";

        await TestDb.OwnerExecuteAsync(setStatus, new { status = "inactive", carla, b });
        try
        {
            Assert.Null(await _access.GetAsync(carla, b));
            Assert.Equal([TestDb.TenantA], (await _access.ListForUserAsync(carla)).Select(t => t.TenantName));
        }
        finally
        {
            await TestDb.OwnerExecuteAsync(setStatus, new { status = "active", carla, b });
        }
    }
}

[Collection(DatabaseCollection.Name)]
public class HomeServiceTests
{
    private readonly IHomeService _home = new HomeService(TestDb.Sessions(), new PlatformSettingsService(TestDb.Sessions()));

    [Fact]
    public async Task El_inicio_de_Ana_coincide_con_lo_que_publica_la_vista_de_Power_BI()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        var data = await _home.GetAsync(new TenantScope(ana, a), propertyId: null);

        var closed = data.Kpis.LastClosedMonth;
        Assert.True(closed.Current.HasData);
        // El día 1 el mes en curso "hasta ayer" no tiene días, y su comparación tampoco.
        var mtd = data.Kpis.MonthToDate;
        if (!mtd.PreviousRange.IsEmpty)
            Assert.True(mtd.Previous.HasData);

        await using var owner = await TestDb.OpenOwnerAsync();
        var expected = await owner.QuerySingleAsync<(int Available, int Occupied, decimal Revenue)>(
            """
            SELECT SUM(nights_available), SUM(nights_occupied), SUM(lodging_revenue_1)
            FROM bi.kpi_daily
            WHERE tenant_id = @a AND kpi_date BETWEEN @from AND @to;
            """,
            new { a, from = closed.CurrentRange.From.ToDateTime(TimeOnly.MinValue), to = closed.CurrentRange.To.ToDateTime(TimeOnly.MinValue) });

        Assert.Equal(expected.Available, closed.Current.NightsAvailable);
        Assert.Equal(expected.Occupied, closed.Current.NightsOccupied);
        Assert.Equal(expected.Revenue, closed.Current.Revenue);
    }

    [Fact]
    public async Task Pedir_la_propiedad_de_otro_cliente_no_muestra_nada_de_ese_cliente()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);
        var propertyOfB = await TestDb.OwnerScalarAsync<int>("SELECT property_id FROM ops.property WHERE name = N'Lofts Palermo';");

        var all = await _home.GetAsync(new TenantScope(ana, a), propertyId: null);
        var data = await _home.GetAsync(new TenantScope(ana, a), propertyOfB);

        Assert.Null(data.SelectedPropertyId);
        Assert.Equal(["Cabañas del Lago"], data.Properties.Select(p => p.Name));
        Assert.Equal(all.Kpis.LastClosedMonth.Current, data.Kpis.LastClosedMonth.Current);
    }

    [Fact]
    public async Task La_carga_con_observaciones_del_seed_aparece_como_alerta()
    {
        var a = await TestDb.TenantIdAsync(TestDb.TenantA);
        var ana = await TestDb.UserIdAsync(TestDb.Ana);

        var data = await _home.GetAsync(new TenantScope(ana, a), propertyId: null);

        Assert.Contains(data.Alerts, alert => alert.Code == "last_upload_warnings");
        Assert.Contains(data.Alerts, alert => alert.Code == "unlinked_listings");
    }

    [Fact]
    public async Task El_cliente_que_solo_trae_totales_recibe_la_alerta_de_montos_estimados()
    {
        var b = await TestDb.TenantIdAsync(TestDb.TenantB);
        var bruno = await TestDb.UserIdAsync(TestDb.Bruno);

        var data = await _home.GetAsync(new TenantScope(bruno, b), propertyId: null);

        Assert.Contains(data.Alerts, alert => alert.Code == "estimated_amounts");
    }

    [Fact]
    public void La_URL_del_tablero_solo_vale_si_es_https()
    {
        static PlatformSettings With(string url)
            => new(new Dictionary<string, string> { [PlatformSettings.PowerBiReportUrl] = url });

        Assert.Null(With("").PowerBiUrl);
        Assert.Null(With("javascript:alert(1)").PowerBiUrl);
        Assert.Null(With("http://app.powerbi.com/x").PowerBiUrl);
        Assert.NotNull(With("https://app.powerbi.com/groups/me/reports/abc").PowerBiUrl);
    }
}
