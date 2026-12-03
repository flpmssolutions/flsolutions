using FLSolutions.Core.Admin;
using FLSolutions.Core.Config;
using FLSolutions.Core.Settings;
using FLSolutions.Core.Tenancy;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>Base de los tests de administración interna: cada test arranca y termina con los datos del seed.</summary>
public abstract class AdminTestBase : IAsyncLifetime
{
    protected int A, B, AnaId, BrunoId, CarlaId, PilotPlanId;
    protected AdminActor Soporte = null!;

    protected readonly ITenantAdminService Tenants = new TenantAdminService(TestDb.Sessions());
    protected readonly IPlanAdminService Plans = new PlanAdminService(TestDb.Sessions());
    protected readonly ISettingsAdminService Settings = new SettingsAdminService(TestDb.Sessions());
    protected readonly IAuditQueryService Audit = new AuditQueryService(TestDb.Sessions());

    public async Task InitializeAsync()
    {
        await TestDb.ResetAsync();
        A = await TestDb.TenantIdAsync(TestDb.TenantA);
        B = await TestDb.TenantIdAsync(TestDb.TenantB);
        AnaId = await TestDb.UserIdAsync(TestDb.Ana);
        BrunoId = await TestDb.UserIdAsync(TestDb.Bruno);
        CarlaId = await TestDb.UserIdAsync(TestDb.Carla);
        Soporte = new AdminActor(await TestDb.UserIdAsync(TestDb.Soporte), TestDb.Soporte);
        PilotPlanId = await TestDb.OwnerScalarAsync<int>("SELECT plan_id FROM ops.subscription_plan WHERE plan_code = 'pilot';");
    }

    public Task DisposeAsync() => TestDb.ResetAsync();

    protected static Task<int> CountAsync(string sql, object? parameters = null) => TestDb.OwnerScalarAsync<int>(sql, parameters);

    protected NewTenantInput NewTenant(string name = "TEST Cabañas del Sur", string email = "duena@prueba.invalid") => new(
        name, "AR", "ARS", "ARS", "USD", PilotPlanId, SubscriptionStatuses.Trial, new DateOnly(2027, 1, 31), null, email, "Dueña Sur");

    protected SubscriptionInput CurrentSubscription(TenantDetail t) => new(
        t.SubscriptionStatus, t.PlanId, t.ContractedUnits, t.TrialEndsOn is { } d ? DateOnly.FromDateTime(d) : null, t.Notes);
}

[Collection(DatabaseCollection.Name)]
public class TenantAdminServiceTests : AdminTestBase
{
    [Fact]
    public async Task La_lista_trae_los_dos_clientes_con_sus_unidades()
    {
        var list = await Tenants.ListAsync(Soporte);

        var a = Assert.Single(list, t => t.TenantId == A);
        Assert.Contains(list, t => t.TenantId == B);
        Assert.Equal(3, a.ActiveUnits);
        Assert.Equal(3, a.UnitLimit);
        Assert.Equal(SubscriptionStatuses.Active, a.SubscriptionStatus);
    }

    [Fact]
    public async Task Un_alta_con_email_nuevo_crea_cliente_suscripcion_y_primer_administrador_auditados()
    {
        var result = await Tenants.CreateAsync(Soporte, NewTenant());

        Assert.True(result.Ok, result.Error);
        var id = result.Value;
        var detail = await Tenants.GetAsync(Soporte, id);
        Assert.Equal(SubscriptionStatuses.Trial, detail!.SubscriptionStatus);
        Assert.Equal(new DateTime(2027, 1, 31), detail.TrialEndsOn);
        var member = Assert.Single(await Tenants.ListMembersAsync(Soporte, id));
        Assert.Equal("duena@prueba.invalid", member.Email);
        Assert.Equal("admin", member.RoleCode);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.user_account WHERE email = N'duena@prueba.invalid' AND entra_object_id IS NULL AND last_login_at_utc IS NULL;"));
        foreach (var action in new[] { "tenant.created", "subscription.created", "membership.invited" })
            Assert.Equal(1, await CountAsync(
                "SELECT COUNT(*) FROM ops.audit_event WHERE tenant_id = @id AND action = @action AND actor_kind = 'platform_admin' AND actor_user_account_id = @soporte;",
                new { id, action, soporte = Soporte.UserAccountId }));
    }

    [Fact]
    public async Task Un_alta_con_un_email_existente_usa_esa_cuenta()
    {
        var accounts = await CountAsync("SELECT COUNT(*) FROM ops.user_account;");

        var result = await Tenants.CreateAsync(Soporte, NewTenant(email: "Carla@Multi.test"));

        Assert.True(result.Ok, result.Error);
        Assert.Equal(accounts, await CountAsync("SELECT COUNT(*) FROM ops.user_account;"));
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.tenant_membership WHERE tenant_id = @id AND user_account_id = @carla AND role_code = 'admin';",
            new { id = result.Value, carla = CarlaId }));
    }

    [Fact]
    public async Task Un_alta_invalida_no_crea_nada()
    {
        var inactivePlan = await TestDb.OwnerScalarAsync<int>(
            "INSERT INTO ops.subscription_plan (plan_code, name, is_active) OUTPUT inserted.plan_id VALUES ('test-viejo', N'TEST viejo', 0);");
        var tenants = await CountAsync("SELECT COUNT(*) FROM ops.tenant;");
        var accounts = await CountAsync("SELECT COUNT(*) FROM ops.user_account;");

        var invalid = new[]
        {
            NewTenant() with { Name = "  " },
            NewTenant(email: "no-es-un-email"),
            NewTenant() with { ReportCurrency2 = "ARS" },
            NewTenant() with { PlanId = inactivePlan },
            NewTenant(name: TestDb.TenantA),
            NewTenant() with { TrialEndsOn = null },
            NewTenant() with { CountryCode = "ZZ" },
        };
        foreach (var input in invalid)
        {
            var result = await Tenants.CreateAsync(Soporte, input);
            Assert.False(result.Ok, $"Debía rechazar: {input}");
            Assert.False(string.IsNullOrWhiteSpace(result.Error));
        }

        Assert.Equal(tenants, await CountAsync("SELECT COUNT(*) FROM ops.tenant;"));
        Assert.Equal(accounts, await CountAsync("SELECT COUNT(*) FROM ops.user_account;"));
    }

    [Fact]
    public async Task Un_cambio_de_suscripcion_queda_auditado_con_el_usuario_de_FL()
    {
        var b = (await Tenants.GetAsync(Soporte, B))!;

        var result = await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription(b) with { Notes = "Piloto de prueba" });

        Assert.True(result.Ok, result.Error);
        Assert.Equal(Soporte.UserAccountId, await TestDb.OwnerScalarAsync<int>(
            "SELECT TOP (1) actor_user_account_id FROM ops.audit_event WHERE tenant_id = @b AND action = 'subscription.updated' ORDER BY audit_event_id DESC;",
            new { b = B }));
    }

    [Fact]
    public async Task Suspender_deja_al_cliente_en_solo_lectura_y_reactivar_lo_devuelve()
    {
        var access = new TenantAccessService(TestDb.Sessions());
        var b = (await Tenants.GetAsync(Soporte, B))!;

        Assert.True((await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription(b) with { Status = SubscriptionStatuses.Suspended })).Ok);
        Assert.True((await access.GetAsync(BrunoId, B))!.IsSuspended);
        Assert.NotNull((await Tenants.GetAsync(Soporte, B))!.SuspendedAtUtc);

        Assert.True((await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription(b) with { Status = SubscriptionStatuses.Active })).Ok);
        Assert.False((await access.GetAsync(BrunoId, B))!.IsSuspended);
        Assert.Null((await Tenants.GetAsync(Soporte, B))!.SuspendedAtUtc);
    }

    [Fact]
    public async Task En_prueba_sin_fecha_de_fin_se_rechaza()
    {
        var a = (await Tenants.GetAsync(Soporte, A))!;
        var result = await Tenants.UpdateSubscriptionAsync(Soporte, A, CurrentSubscription(a) with { Status = SubscriptionStatuses.Trial, TrialEndsOn = null });
        Assert.False(result.Ok);
        Assert.Equal(SubscriptionStatuses.Active, (await Tenants.GetAsync(Soporte, A))!.SubscriptionStatus);
    }

    [Fact]
    public async Task Un_plan_desactivado_solo_lo_conserva_quien_ya_lo_tiene()
    {
        var plan = await Plans.CreateAsync(Soporte, new PlanInput("test-legado", "TEST Legado", 5, true));
        var b = (await Tenants.GetAsync(Soporte, B))!;
        Assert.True((await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription(b) with { PlanId = plan.Value })).Ok);
        Assert.True((await Plans.UpdateAsync(Soporte, plan.Value, new PlanInput(null, "TEST Legado", 5, false))).Ok);

        var keepsIt = await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription((await Tenants.GetAsync(Soporte, B))!) with { Notes = "sigue" });
        var a = (await Tenants.GetAsync(Soporte, A))!;
        var newcomer = await Tenants.UpdateSubscriptionAsync(Soporte, A, CurrentSubscription(a) with { PlanId = plan.Value });

        Assert.True(keepsIt.Ok, keepsIt.Error);
        Assert.False(newcomer.Ok);
        Assert.Equal(PilotPlanId, (await Tenants.GetAsync(Soporte, A))!.PlanId);
    }

    [Fact]
    public async Task Bajar_las_unidades_contratadas_no_toca_las_existentes_y_bloquea_el_alta()
    {
        var a = (await Tenants.GetAsync(Soporte, A))!;

        var result = await Tenants.UpdateSubscriptionAsync(Soporte, A, CurrentSubscription(a) with { ContractedUnits = 2 });

        Assert.True(result.Ok, result.Error);
        Assert.Equal(3, (await Tenants.GetAsync(Soporte, A))!.ActiveUnits);
        var property = await TestDb.OwnerScalarAsync<int>("SELECT property_id FROM ops.property WHERE tenant_id = @a AND name = N'Cabañas del Lago';", new { a = A });
        var add = await new PropertyService(TestDb.Sessions()).AddUnitAsync(new TenantScope(AnaId, A), property, new UnitInput("TEST Cabaña extra", 2));
        Assert.False(add.Ok);
    }
}

[Collection(DatabaseCollection.Name)]
public class PlatformAdminServiceTests : AdminTestBase
{
    [Fact]
    public async Task Crear_y_editar_un_plan_deja_eventos_en_la_auditoria_de_plataforma()
    {
        var created = await Plans.CreateAsync(Soporte, new PlanInput("test-inicial", "TEST Inicial", 5, true));
        Assert.True(created.Ok, created.Error);
        Assert.True((await Plans.UpdateAsync(Soporte, created.Value, new PlanInput(null, "TEST Inicial", 8, true))).Ok);

        var duplicated = await Plans.CreateAsync(Soporte, new PlanInput("test-inicial", "Otro", null, true));
        Assert.False(duplicated.Ok);

        var events = (await Audit.ListPlatformAsync(Soporte, "subscription_plan")).Where(e => e.ResourceId == created.Value.ToString()).ToList();
        Assert.Contains(events, e => e.Action == "plan.created" && e.ActorEmail == TestDb.Soporte);
        var updated = Assert.Single(events, e => e.Action == "plan.updated");
        Assert.Contains("\"max_units\":5", updated.Details);
        Assert.Contains("\"max_units\":8", updated.Details);
    }

    [Fact]
    public async Task Un_codigo_de_plan_invalido_se_rechaza()
    {
        Assert.False((await Plans.CreateAsync(Soporte, new PlanInput("Con Espacios", "TEST", null, true))).Ok);
        Assert.False((await Plans.CreateAsync(Soporte, new PlanInput("test-x", "TEST", 0, true))).Ok);
    }

    [Fact]
    public async Task Los_ajustes_invalidos_se_rechazan_sin_cambios()
    {
        Assert.False((await Settings.UpdateAsync(Soporte, "alert_days_without_upload", "-3")).Ok);
        Assert.False((await Settings.UpdateAsync(Soporte, "alert_estimated_nights_pct", "150")).Ok);
        Assert.False((await Settings.UpdateAsync(Soporte, "powerbi_report_url", "http://inseguro.test/reporte")).Ok);
        Assert.False((await Settings.UpdateAsync(Soporte, "clave_inventada", "1")).Ok);

        var privacy = await Settings.UpdateAsync(Soporte, "guest_min_group_size", "2");
        Assert.False(privacy.Ok);
        Assert.Contains("privacidad", privacy.Error);

        Assert.Equal("7", await TestDb.OwnerScalarAsync<string>("SELECT setting_value FROM ops.platform_setting WHERE setting_key = 'alert_days_without_upload';"));
        Assert.Equal("5", await TestDb.OwnerScalarAsync<string>("SELECT setting_value FROM ops.platform_setting WHERE setting_key = 'guest_min_group_size';"));
    }

    [Fact]
    public async Task La_URL_del_tablero_habilita_el_boton_del_inicio_y_queda_en_el_historial()
    {
        const string url = "https://app.powerbi.com/groups/me/reports/test";
        var result = await Settings.UpdateAsync(Soporte, "powerbi_report_url", url);

        Assert.True(result.Ok, result.Error);
        var settings = await new PlatformSettingsService(TestDb.Sessions()).GetAsync();
        Assert.Equal(new Uri(url), settings.PowerBiUrl);
        var last = (await Audit.ListPlatformAsync(Soporte, "platform_setting")).First();
        Assert.Equal("setting.updated", last.Action);
        Assert.Equal("powerbi_report_url", last.ResourceId);
        Assert.Contains(url, last.Details);
    }

    [Fact]
    public async Task La_auditoria_de_un_cliente_no_trae_eventos_de_otro()
    {
        var b = (await Tenants.GetAsync(Soporte, B))!;
        await Tenants.UpdateSubscriptionAsync(Soporte, B, CurrentSubscription(b) with { Notes = "solo de B" });

        var ofA = await Audit.ListTenantAsync(Soporte, A);
        var ofB = await Audit.ListTenantAsync(Soporte, B);

        Assert.DoesNotContain(ofA, e => e.Details?.Contains("solo de B") == true);
        Assert.Contains(ofB, e => e.Details?.Contains("solo de B") == true && e.ActorEmail == TestDb.Soporte);
        Assert.Equal(Math.Min(200, await CountAsync("SELECT COUNT(*) FROM ops.audit_event WHERE tenant_id = @a;", new { a = A })), ofA.Count);
    }
}
