using FLSolutions.Core.Data;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Options;

namespace FLSolutions.Tests.Support;

/// <summary>
/// Base de las pruebas de integración: una copia aparte (por defecto <c>FLSolutions_Test</c>) publicada con
/// <c>DeployEnvironment=dev</c>, para no ensuciar la base que lee Power BI. Se cambia con las variables
/// de entorno <c>FLS_TEST_SERVER</c> y <c>FLS_TEST_DATABASE</c>.
/// </summary>
public static class TestDb
{
    public const string TenantA = "Tenant A — Cabañas del Lago";
    public const string TenantB = "Tenant B — Lofts Palermo";
    public const string Ana = "ana@tenant-a.test";
    public const string Bruno = "bruno@tenant-b.test";
    public const string Carla = "carla@multi.test";
    public const string Soporte = "soporte@fl.test";

    public static string Server => Environment.GetEnvironmentVariable("FLS_TEST_SERVER") ?? @".\SQLEXPRESS";
    public static string Database => Environment.GetEnvironmentVariable("FLS_TEST_DATABASE") ?? "FLSolutions_Test";

    public static string ConnectionString(string application = "FLSolutions.Tests")
        => $"Server={Server};Database={Database};Integrated Security=true;TrustServerCertificate=true;Application Name={application}";

    public static DatabaseOptions Options() => new()
    {
        Portal = new DbIdentityOptions { ConnectionString = ConnectionString(), ExecuteAsUser = "dev_portal" },
        Job = new DbIdentityOptions { ConnectionString = ConnectionString(), ExecuteAsUser = "dev_job" },
        Admin = new DbIdentityOptions { ConnectionString = ConnectionString(), ExecuteAsUser = "dev_admin" },
    };

    public static IDbSessionFactory Sessions() => new DbSessionFactory(Microsoft.Extensions.Options.Options.Create(Options()));

    /// <summary>Configuración del portal apuntando a la base de pruebas.</summary>
    public static Dictionary<string, string?> PortalConfiguration() => new()
    {
        ["Database:Portal:ConnectionString"] = ConnectionString("FLSolutions.Portal.Tests"),
        ["Database:Portal:ExecuteAsUser"] = "dev_portal",
        ["Database:Job:ConnectionString"] = ConnectionString("FLSolutions.Job.Tests"),
        ["Database:Job:ExecuteAsUser"] = "dev_job",
        ["Database:Admin:ConnectionString"] = ConnectionString("FLSolutions.Admin.Tests"),
        ["Database:Admin:ExecuteAsUser"] = "dev_admin",
        // Los tests llaman al proceso en segundo plano a mano (RunPendingWorkAsync), nunca en un hilo aparte.
        ["BackgroundWork:Enabled"] = "false",
        ["Files:Root"] = TestFiles.Root,
    };

    /// <summary>
    /// Conexión como dueño de la base (pasa por alto el RLS). Solo para preparar y restaurar datos de un test
    /// y para calcular el valor esperado; nunca para lo que se está probando.
    /// </summary>
    public static async Task<SqlConnection> OpenOwnerAsync()
    {
        var connection = new SqlConnection(ConnectionString("FLSolutions.Tests.Owner"));
        await connection.OpenAsync();
        return connection;
    }

    public static async Task<T> OwnerScalarAsync<T>(string sql, object? parameters = null)
    {
        await using var connection = await OpenOwnerAsync();
        return (await Dapper.SqlMapper.ExecuteScalarAsync<T>(connection, sql, parameters))!;
    }

    public static async Task OwnerExecuteAsync(string sql, object? parameters = null)
    {
        await using var connection = await OpenOwnerAsync();
        await Dapper.SqlMapper.ExecuteAsync(connection, sql, parameters);
    }

    /// <summary>
    /// Deja los datos de prueba como los publica el seed: borra lo que crean los tests (todo lo que se llama
    /// "TEST ..." y los usuarios "@prueba.invalid") y restaura roles, estados, límites y monedas.
    /// El portal no borra nada; esto lo hace el dueño de la base y solo en la base de pruebas.
    /// </summary>
    public static Task ResetAsync() => OwnerExecuteAsync(
        """
        DECLARE @a INT = (SELECT tenant_id FROM ops.tenant WHERE name = @tenantA);
        DECLARE @b INT = (SELECT tenant_id FROM ops.tenant WHERE name = @tenantB);

        DELETE FROM ops.recalc_request;

        /* Administración: clientes "TEST ..." creados por los tests, con su suscripción, membresías y auditoría. */
        DECLARE @test_tenants TABLE (tenant_id INT PRIMARY KEY);
        INSERT INTO @test_tenants SELECT tenant_id FROM ops.tenant WHERE name LIKE N'TEST %';
        DELETE FROM ops.audit_event WHERE tenant_id IN (SELECT tenant_id FROM @test_tenants);
        DELETE FROM ops.tenant_membership WHERE tenant_id IN (SELECT tenant_id FROM @test_tenants);
        DELETE FROM ops.subscription WHERE tenant_id IN (SELECT tenant_id FROM @test_tenants);
        DELETE FROM ops.tenant WHERE tenant_id IN (SELECT tenant_id FROM @test_tenants);

        /* Cargas de los tests (archivos "TEST..."), sus reservas ("TEST-...") y lo que calcularon para unidades TEST. */
        DECLARE @uploads TABLE (upload_id INT PRIMARY KEY);
        INSERT INTO @uploads SELECT upload_id FROM ops.upload_batch WHERE file_name LIKE N'TEST%';
        DECLARE @reservations TABLE (reservation_id INT PRIMARY KEY);
        INSERT INTO @reservations SELECT reservation_id FROM analytics.reservation
        WHERE source_reservation_id LIKE N'TEST-%' OR last_upload_id IN (SELECT upload_id FROM @uploads);

        DECLARE @test_properties TABLE (property_id INT PRIMARY KEY);
        INSERT INTO @test_properties SELECT property_id FROM ops.property WHERE name LIKE N'TEST %';
        DELETE FROM analytics.unit_availability_daily
        WHERE reservation_id IN (SELECT reservation_id FROM @reservations)
           OR property_id IN (SELECT property_id FROM @test_properties)
           OR unit_id IN (SELECT unit_id FROM ops.unit WHERE name LIKE N'TEST %');

        DELETE FROM analytics.reservation_status_history WHERE reservation_id IN (SELECT reservation_id FROM @reservations) OR upload_id IN (SELECT upload_id FROM @uploads);
        DELETE FROM analytics.reservation_night WHERE reservation_id IN (SELECT reservation_id FROM @reservations);
        DELETE FROM analytics.guest_profile WHERE reservation_id IN (SELECT reservation_id FROM @reservations);
        DELETE FROM analytics.reservation WHERE reservation_id IN (SELECT reservation_id FROM @reservations);
        DELETE FROM staging.reservation WHERE upload_id IN (SELECT upload_id FROM @uploads);
        DELETE FROM ops.upload_row_error WHERE upload_id IN (SELECT upload_id FROM @uploads);
        DELETE FROM ops.upload_status_history WHERE upload_id IN (SELECT upload_id FROM @uploads);
        DELETE FROM ops.upload_batch WHERE upload_id IN (SELECT upload_id FROM @uploads);

        DELETE FROM analytics.kpi_channel_daily WHERE property_id IN (SELECT property_id FROM @test_properties);
        DELETE FROM analytics.kpi_channel_monthly WHERE property_id IN (SELECT property_id FROM @test_properties);
        DELETE FROM analytics.kpi_daily WHERE property_id IN (SELECT property_id FROM @test_properties);
        DELETE FROM analytics.kpi_monthly WHERE property_id IN (SELECT property_id FROM @test_properties);

        /* Mapeos de los tests y la plantilla de FL. Las versiones son inmutables: solo el dueño, solo acá. */
        IF EXISTS (SELECT 1 FROM ops.import_mapping WHERE name LIKE N'TEST%' OR name = N'Plantilla FL')
        BEGIN
            DISABLE TRIGGER ops.tr_mapping_version_immutable ON ops.mapping_version;
            BEGIN TRY
                DELETE v FROM ops.mapping_version AS v
                INNER JOIN ops.import_mapping AS m ON m.tenant_id = v.tenant_id AND m.import_mapping_id = v.import_mapping_id
                WHERE m.name LIKE N'TEST%' OR m.name = N'Plantilla FL';
            END TRY
            BEGIN CATCH
                ENABLE TRIGGER ops.tr_mapping_version_immutable ON ops.mapping_version;
                THROW;
            END CATCH;
            ENABLE TRIGGER ops.tr_mapping_version_immutable ON ops.mapping_version;
            DELETE FROM ops.import_mapping WHERE name LIKE N'TEST%' OR name = N'Plantilla FL';
        END;
        UPDATE ops.import_mapping SET is_active = 1 WHERE is_active = 0;

        DELETE FROM ops.unit_source_ref WHERE source_unit_ref LIKE N'TEST %';
        DELETE FROM ops.unit WHERE name LIKE N'TEST %' OR property_id IN (SELECT property_id FROM ops.property WHERE name LIKE N'TEST %');
        DELETE FROM ops.property WHERE name LIKE N'TEST %';

        DELETE FROM ops.report_setting WHERE user_account_id IN (SELECT user_account_id FROM ops.user_account WHERE email IN (@carla) OR email LIKE N'%@prueba.invalid');
        DELETE FROM ops.tenant_membership WHERE user_account_id IN (SELECT user_account_id FROM ops.user_account WHERE email LIKE N'%@prueba.invalid');
        DELETE FROM ops.user_account WHERE email LIKE N'%@prueba.invalid';

        UPDATE m SET m.status_code = 'active',
                     m.role_code = CASE WHEN u.email IN (@ana, @bruno) THEN 'admin' ELSE 'member' END
        FROM ops.tenant_membership AS m
        INNER JOIN ops.user_account AS u ON u.user_account_id = m.user_account_id
        WHERE m.tenant_id IN (@a, @b)
          AND (m.status_code <> 'active' OR m.role_code <> CASE WHEN u.email IN (@ana, @bruno) THEN 'admin' ELSE 'member' END);

        UPDATE ops.subscription SET contracted_units = 3, status_code = 'active' WHERE tenant_id = @a AND (contracted_units <> 3 OR status_code <> 'active');
        UPDATE ops.subscription SET contracted_units = 2, status_code = 'trial' WHERE tenant_id = @b AND (contracted_units <> 2 OR status_code <> 'trial');

        /* Plan, nota, suspensión y fin de prueba que puede tocar la administración; después, los planes "test-...". */
        DECLARE @pilot INT = (SELECT plan_id FROM ops.subscription_plan WHERE plan_code = 'pilot');
        UPDATE ops.subscription SET plan_id = @pilot, notes = NULL, suspended_at_utc = NULL, trial_ends_on = NULL
        WHERE tenant_id = @a AND (plan_id <> @pilot OR notes IS NOT NULL OR suspended_at_utc IS NOT NULL OR trial_ends_on IS NOT NULL);
        UPDATE ops.subscription SET plan_id = @pilot, notes = NULL, suspended_at_utc = NULL, trial_ends_on = COALESCE(trial_ends_on, DATEADD(DAY, 30, started_on))
        WHERE tenant_id = @b AND (plan_id <> @pilot OR notes IS NOT NULL OR suspended_at_utc IS NOT NULL OR trial_ends_on IS NULL);
        DELETE FROM ops.subscription_plan WHERE plan_code LIKE 'test-%';
        UPDATE ops.subscription_plan SET is_active = 1, name = N'Piloto', max_units = 10 WHERE plan_code = 'pilot' AND (is_active = 0 OR name <> N'Piloto' OR max_units <> 10);

        /* Ajustes de la plataforma que se editan desde la administración (valores del seed). */
        UPDATE s SET s.setting_value = v.value
        FROM ops.platform_setting AS s
        INNER JOIN (VALUES ('powerbi_report_url', N''), ('alert_days_without_upload', N'7'),
                           ('alert_estimated_nights_pct', N'30'), ('alert_unit_idle_days', N'60')) AS v (setting_key, value)
            ON v.setting_key = s.setting_key
        WHERE s.setting_value <> v.value;
        UPDATE ops.tenant SET report_currency_1 = 'ARS', report_currency_2 = 'USD'
        WHERE tenant_id IN (@a, @b) AND (report_currency_1 <> 'ARS' OR report_currency_2 <> 'USD');

        UPDATE ops.property SET status_code = 'active', exclude_owner_block_from_availability = 1, city = N'San Carlos de Bariloche'
        WHERE tenant_id = @a AND name = N'Cabañas del Lago';
        UPDATE ops.property SET status_code = 'active', exclude_owner_block_from_availability = 1
        WHERE tenant_id = @b AND name = N'Lofts Palermo';
        UPDATE ops.unit SET status_code = 'active' WHERE tenant_id IN (@a, @b) AND status_code <> 'active';
        """,
        new { tenantA = TenantA, tenantB = TenantB, ana = Ana, bruno = Bruno, carla = Carla });

    public static Task<int> TenantIdAsync(string name)
        => OwnerScalarAsync<int>("SELECT tenant_id FROM ops.tenant WHERE name = @name;", new { name });

    public static Task<int> UserIdAsync(string email)
        => OwnerScalarAsync<int>("SELECT user_account_id FROM ops.user_account WHERE email = @email;", new { email });
}

/// <summary>Todas las pruebas que tocan la base corren de a una: algunas cambian filas compartidas y las restauran.</summary>
[CollectionDefinition(Name, DisableParallelization = true)]
public sealed class DatabaseCollection
{
    public const string Name = "base de datos";
}
