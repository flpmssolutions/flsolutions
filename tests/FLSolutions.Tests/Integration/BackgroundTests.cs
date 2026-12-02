using FLSolutions.Core.Background;
using FLSolutions.Core.Config;
using FLSolutions.Core.Imports;
using FLSolutions.Core.Tenancy;
using FLSolutions.Tests.Support;
using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Options;

namespace FLSolutions.Tests.Integration;

/// <summary>Registra los pedidos de actualización del tablero en lugar de llamar a Power BI.</summary>
public sealed class FakePowerBiRefresher : IPowerBiRefresher
{
    public List<int> Requests { get; } = [];

    public Task RequestRefreshAsync(int tenantId, CancellationToken ct = default)
    {
        Requests.Add(tenantId);
        return Task.CompletedTask;
    }
}

[Collection(DatabaseCollection.Name)]
public class BackgroundWorkTests : UploadTestBase
{
    private const string UnitA = "TEST Unidad A1";
    private const string UnitB = "TEST Unidad B1";

    private readonly FakePowerBiRefresher _powerBi = new();
    private BackgroundWorkRunner Runner => new(
        TestDb.Sessions(), TestFiles.Store(), _powerBi, Options.Create(new BackgroundWorkOptions()), NullLogger<BackgroundWorkRunner>.Instance);

    private int _propertyA, _unitA;

    private async Task CreateUnitsAsync()
        => (_propertyA, _unitA) = await TestFiles.CreateTestUnitAsync(A, "TEST Propiedad Cargas", UnitA);

    /// <summary>Sube y confirma un archivo de la plantilla de FL.</summary>
    private async Task<int> UploadAndConfirmAsync(TenantScope scope, byte[] content, string fileName = "TEST reservas.csv")
    {
        var created = await UploadAsync(scope, content, fileName);
        Assert.Equal(UploadStatus.RequiresConfirmation, created.StatusCode);
        Assert.True((await Uploads.ConfirmAsync(scope, created.UploadId)).Ok);
        return created.UploadId;
    }

    [Fact]
    public async Task Una_carga_confirmada_se_importa_de_punta_a_punta()
    {
        await CreateUnitsAsync();
        var uploadId = await UploadAndConfirmAsync(AnaInA, TestFiles.TemplateCsv(
            new TestFiles.Row("TEST-1", UnitA, "Confirmada", "10/01/2026", "13/01/2026"),
            new TestFiles.Row("TEST-2", UnitA, "Confirmada", "20/01/2026", "22/01/2026", Total: "200000")));

        var summary = await Runner.RunPendingWorkAsync();

        Assert.Equal(0, summary.Failures);
        var detail = await Uploads.GetAsync(AnaInA, uploadId);
        Assert.Equal(UploadStatus.Completed, detail!.StatusCode);
        Assert.Equal(2, detail.RowsAccepted);
        Assert.Equal(2, await CountAsync(
            "SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a AND unit_id = @unit AND last_upload_id = @uploadId;",
            new { a = A, unit = _unitA, uploadId }));
        Assert.Equal(5, await CountAsync(
            "SELECT SUM(nights_occupied) FROM bi.kpi_daily WHERE tenant_id = @a AND property_id = @p;", new { a = A, p = _propertyA }));
        Assert.Equal([A], _powerBi.Requests);
    }

    [Fact]
    public async Task Las_filas_con_errores_se_rechazan_y_la_carga_termina_con_observaciones()
    {
        await CreateUnitsAsync();
        var uploadId = await UploadAndConfirmAsync(AnaInA, TestFiles.TemplateCsv(
            new TestFiles.Row("TEST-1", UnitA, "Confirmada", "10/01/2026", "13/01/2026"),
            new TestFiles.Row("TEST-2", UnitA, "Confirmada", "31/02/2026", "03/03/2026"),
            new TestFiles.Row("TEST-3", "TEST No existe", "Confirmada", "10/01/2026", "13/01/2026")));

        await Runner.RunPendingWorkAsync();

        var detail = await Uploads.GetAsync(AnaInA, uploadId);
        Assert.Equal(UploadStatus.CompletedWithWarnings, detail!.StatusCode);
        Assert.Equal(1, detail.RowsAccepted);
        Assert.Equal(2, detail.RowsRejected);
        var errors = await Uploads.ListErrorsAsync(AnaInA, uploadId);
        Assert.Contains(errors, e => e.SourceRowNumber == 3 && e.ErrorCode == "invalid_date" && e.ColumnName == CanonicalFields.CheckIn);
        Assert.Contains(errors, e => e.SourceRowNumber == 4 && e.ErrorCode == "unknown_unit");
        Assert.DoesNotContain(errors, e => e.SourceRowNumber == 3 && e.ErrorCode == "missing_required_value" && e.ColumnName == CanonicalFields.CheckIn);
        Assert.All(errors, e => Assert.DoesNotContain("31/02/2026", e.Message));
    }

    [Fact]
    public async Task Leer_el_archivo_dos_veces_no_duplica_la_zona_de_espera()
    {
        await CreateUnitsAsync();
        var uploadId = await UploadAndConfirmAsync(AnaInA, TestFiles.TemplateCsv(
            new TestFiles.Row("TEST-1", UnitA, "Confirmada", "10/01/2026", "13/01/2026"),
            new TestFiles.Row("TEST-2", UnitA, "Confirmada", "99/99/2026", "13/01/2026")));

        await using (var session = await TestDb.Sessions().OpenAsync(Core.Data.DbRole.Job, null, A))
        {
            Assert.Null(await StagingWriter.WriteAsync(session.Connection, TestFiles.Store(), A, uploadId, default));
            Assert.Null(await StagingWriter.WriteAsync(session.Connection, TestFiles.Store(), A, uploadId, default));
        }

        Assert.Equal(2, await CountAsync("SELECT COUNT(*) FROM staging.reservation WHERE upload_id = @uploadId;", new { uploadId }));
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @uploadId AND error_code = 'invalid_date';", new { uploadId }));
        Assert.Equal(UploadStatus.Validating, await StatusAsync(uploadId));
    }

    [Fact]
    public async Task Un_archivo_que_ya_no_esta_deja_la_carga_fallida_y_el_otro_cliente_se_procesa_igual()
    {
        await CreateUnitsAsync();
        await TestFiles.CreateTestUnitAsync(B, "TEST Propiedad Cargas B", UnitB, "USD");
        var lost = await UploadAndConfirmAsync(AnaInA, TestFiles.TemplateCsv(new TestFiles.Row("TEST-1", UnitA, "Confirmada", "10/01/2026", "13/01/2026")));
        var fine = await UploadAndConfirmAsync(BrunoInB, TestFiles.TemplateCsv(new TestFiles.Row("TEST-B1", UnitB, "Confirmada", "10/01/2026", "13/01/2026", "USD", "300")));
        File.Delete(Path.Combine(TestFiles.Root, A.ToString(), lost.ToString(), "TEST_reservas.csv"));

        await Runner.RunPendingWorkAsync();

        var failed = await Uploads.GetAsync(AnaInA, lost);
        Assert.Equal(UploadStatus.Failed, failed!.StatusCode);
        Assert.Equal("invalid_file", failed.ErrorCode);
        Assert.Equal(UploadStatus.Completed, (await Uploads.GetAsync(BrunoInB, fine))!.StatusCode);
        Assert.Equal([B], _powerBi.Requests);
    }

    [Fact]
    public async Task Desactivar_una_unidad_desde_el_portal_se_refleja_en_los_indicadores()
    {
        await CreateUnitsAsync();
        await UploadAndConfirmAsync(AnaInA, TestFiles.TemplateCsv(new TestFiles.Row("TEST-1", UnitA, "Confirmada", "10/01/2026", "13/01/2026")));
        await Runner.RunPendingWorkAsync();
        var today = await TestDb.OwnerScalarAsync<DateTime>("SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'Argentina Standard Time' AS DATE);");
        const string availableFrom = "SELECT ISNULL(SUM(nights_available), 0) FROM bi.kpi_daily WHERE tenant_id = @a AND property_id = @p AND kpi_date >= @today;";
        Assert.True(await CountAsync(availableFrom, new { a = A, p = _propertyA, today }) > 0);

        var result = await new PropertyService(TestDb.Sessions()).SetUnitStatusAsync(AnaInA, _unitA, active: false);
        Assert.True(result.Ok, result.Error);
        var summary = await Runner.RunPendingWorkAsync();

        Assert.True(summary.RecalcRequests >= 1);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.recalc_request WHERE tenant_id = @a AND status_code <> 'done';", new { a = A }));
        Assert.Equal(0, await CountAsync(availableFrom, new { a = A, p = _propertyA, today }));
        Assert.Equal(3, await CountAsync(
            "SELECT SUM(nights_occupied) FROM bi.kpi_daily WHERE tenant_id = @a AND property_id = @p;", new { a = A, p = _propertyA }));
    }

    [Fact]
    public async Task Sin_trabajo_pendiente_no_hace_nada()
    {
        var summary = await Runner.RunPendingWorkAsync();
        Assert.Equal(new WorkSummary(0, 0, 0), summary);
        Assert.Empty(_powerBi.Requests);
    }
}
