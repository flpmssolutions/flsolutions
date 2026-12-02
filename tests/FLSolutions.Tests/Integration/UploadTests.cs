using System.Security.Cryptography;
using FLSolutions.Core.Imports;
using FLSolutions.Core.Tenancy;
using FLSolutions.Tests.Support;

namespace FLSolutions.Tests.Integration;

/// <summary>Base de los tests de cargas: cada test arranca y termina con los datos del seed.</summary>
public abstract class UploadTestBase : IAsyncLifetime
{
    protected int A, B, AnaId, BrunoId, CarlaId;
    protected TenantScope AnaInA => new(AnaId, A);
    protected TenantScope BrunoInB => new(BrunoId, B);
    protected TenantScope CarlaInA => new(CarlaId, A);

    protected readonly IUploadService Uploads = new UploadService(TestDb.Sessions(), TestFiles.Store());
    protected readonly IMappingService Mappings = new MappingService(TestDb.Sessions());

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

    protected async Task<UploadCreated> UploadAsync(TenantScope scope, byte[] content, string fileName = "TEST reservas.csv")
    {
        var result = await Uploads.CreateAsync(scope, fileName, new MemoryStream(content));
        Assert.True(result.Ok, result.Error);
        return result.Value!;
    }

    protected static Task<int> CountAsync(string sql, object? parameters = null) => TestDb.OwnerScalarAsync<int>(sql, parameters);

    protected static Task<string> StatusAsync(int uploadId)
        => TestDb.OwnerScalarAsync<string>("SELECT status_code FROM ops.upload_batch WHERE upload_id = @uploadId;", new { uploadId });

    protected static readonly TestFiles.Row Sample = new("TEST-1", "TEST Unidad A1", "Confirmada", "10/01/2026", "13/01/2026");
}

[Collection(DatabaseCollection.Name)]
public class UploadServiceTests : UploadTestBase
{
    [Fact]
    public async Task La_plantilla_de_FL_se_reconoce_sola_y_el_archivo_queda_guardado()
    {
        var content = TestFiles.TemplateCsv(Sample);

        var created = await UploadAsync(AnaInA, content);

        Assert.Equal(UploadStatus.RequiresConfirmation, created.StatusCode);
        var detail = await Uploads.GetAsync(AnaInA, created.UploadId);
        Assert.NotNull(detail);
        Assert.Equal(FlTemplate.MappingName, detail!.MappingName);
        Assert.Equal($"{A}/{created.UploadId}/TEST_reservas.csv", detail.BlobPath);
        Assert.Equal(AnaId, detail.UploadedByUserId);
        Assert.Equal(1, detail.RowsRead);
        Assert.True(File.Exists(Path.Combine(TestFiles.Root, A.ToString(), created.UploadId.ToString(), "TEST_reservas.csv")));

        var hash = await TestDb.OwnerScalarAsync<byte[]>("SELECT file_hash FROM ops.upload_batch WHERE upload_id = @id;", new { id = created.UploadId });
        Assert.Equal(SHA256.HashData(content), hash);
        Assert.Equal(2, await CountAsync(
            "SELECT COUNT(*) FROM ops.upload_status_history WHERE upload_id = @id AND actor_user_account_id = @ana;",
            new { id = created.UploadId, ana = AnaId }));
    }

    [Fact]
    public async Task Un_formato_nuevo_queda_esperando_el_mapeo()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        Assert.Equal(UploadStatus.RequiresMapping, created.StatusCode);
    }

    [Fact]
    public async Task Un_archivo_ilegible_queda_como_carga_fallida()
    {
        var result = await Uploads.CreateAsync(AnaInA, "TEST roto.xlsx", new MemoryStream([1, 2, 3, 4, 5]));

        Assert.False(result.Ok);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.upload_batch WHERE tenant_id = @a AND file_name = N'TEST roto.xlsx' AND status_code = 'failed' AND error_code = 'invalid_file';",
            new { a = A }));
    }

    [Theory]
    [InlineData("TEST viejo.xls", ".xlsx")]
    [InlineData("TEST datos.pdf", ".csv o .xlsx")]
    public async Task Un_formato_no_admitido_se_rechaza_sin_crear_la_carga(string fileName, string hint)
    {
        var result = await Uploads.CreateAsync(AnaInA, fileName, new MemoryStream([1, 2, 3]));

        Assert.False(result.Ok);
        Assert.Contains(hint, result.Error);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.upload_batch WHERE file_name = @fileName;", new { fileName }));
    }

    [Fact]
    public async Task Un_archivo_de_mas_de_10_MB_se_rechaza_sin_crear_la_carga()
    {
        var result = await Uploads.CreateAsync(AnaInA, "TEST grande.csv", new MemoryStream(new byte[10 * 1024 * 1024 + 1]));

        Assert.False(result.Ok);
        Assert.Contains("10 MB", result.Error);
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.upload_batch WHERE file_name = N'TEST grande.csv';"));
    }

    [Fact]
    public async Task Una_carga_de_otro_cliente_no_existe()
    {
        var created = await UploadAsync(AnaInA, TestFiles.TemplateCsv(Sample));

        Assert.Null(await Uploads.GetAsync(BrunoInB, created.UploadId));
        Assert.Empty(await Uploads.ListErrorsAsync(BrunoInB, created.UploadId));
        Assert.DoesNotContain(await Uploads.ListAsync(BrunoInB), u => u.UploadId == created.UploadId);
        Assert.False((await Uploads.ConfirmAsync(BrunoInB, created.UploadId)).Ok);
        Assert.False((await Uploads.CancelAsync(BrunoInB, isAdmin: true, created.UploadId)).Ok);
        Assert.Equal(UploadStatus.RequiresConfirmation, await StatusAsync(created.UploadId));
    }

    [Fact]
    public async Task Confirmar_deja_la_carga_validando_con_quien_confirmo_en_el_historial()
    {
        var created = await UploadAsync(AnaInA, TestFiles.TemplateCsv(Sample));

        var result = await Uploads.ConfirmAsync(AnaInA, created.UploadId);

        Assert.True(result.Ok, result.Error);
        Assert.Equal(UploadStatus.Validating, await StatusAsync(created.UploadId));
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.upload_status_history WHERE upload_id = @id AND to_status_code = 'validating' AND actor_kind = 'user' AND actor_user_account_id = @ana;",
            new { id = created.UploadId, ana = AnaId }));
        Assert.False((await Uploads.ConfirmAsync(AnaInA, created.UploadId)).Ok, "No se confirma dos veces");
    }

    [Fact]
    public async Task Una_carga_sin_mapeo_no_se_puede_confirmar()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));

        Assert.False((await Uploads.ConfirmAsync(AnaInA, created.UploadId)).Ok);
        Assert.Equal(UploadStatus.RequiresMapping, await StatusAsync(created.UploadId));
    }

    [Fact]
    public async Task Cancelar_solo_antes_de_procesar_y_solo_quien_la_subio_o_un_administrador()
    {
        var anas = await UploadAsync(AnaInA, TestFiles.TemplateCsv(Sample));
        var carlas = await UploadAsync(CarlaInA, TestFiles.CustomCsv(Sample));

        Assert.False((await Uploads.CancelAsync(CarlaInA, isAdmin: false, anas.UploadId)).Ok, "Un miembro no cancela la carga de otro");
        Assert.True((await Uploads.CancelAsync(CarlaInA, isAdmin: false, carlas.UploadId)).Ok);
        Assert.Equal(UploadStatus.Cancelled, await StatusAsync(carlas.UploadId));

        await Uploads.ConfirmAsync(AnaInA, anas.UploadId);
        var late = await Uploads.CancelAsync(AnaInA, isAdmin: true, anas.UploadId);
        Assert.False(late.Ok);
        Assert.Equal(UploadStatus.Validating, await StatusAsync(anas.UploadId));
        Assert.False((await Uploads.ConfirmAsync(CarlaInA, carlas.UploadId)).Ok, "Una cancelada no vuelve");
    }

    [Fact]
    public async Task Un_archivo_identico_a_uno_completado_se_avisa_solo_dentro_del_cliente()
    {
        var content = TestFiles.TemplateCsv(Sample);
        var first = await UploadAsync(AnaInA, content);
        await TestDb.OwnerExecuteAsync(
            "UPDATE ops.upload_batch SET status_code = 'completed', completed_at_utc = SYSUTCDATETIME() WHERE upload_id = @id;",
            new { id = first.UploadId });

        var second = await UploadAsync(AnaInA, content, "TEST reservas otra vez.csv");
        var other = await UploadAsync(BrunoInB, content);

        var identical = await Uploads.FindIdenticalCompletedAsync(AnaInA, second.UploadId);
        Assert.NotNull(identical);
        Assert.Equal(first.UploadId, identical!.UploadId);
        Assert.Null(await Uploads.FindIdenticalCompletedAsync(BrunoInB, other.UploadId));
        Assert.Null(await Uploads.FindIdenticalCompletedAsync(AnaInA, first.UploadId));
    }
}

[Collection(DatabaseCollection.Name)]
public class MappingServiceTests : UploadTestBase
{
    private async Task<(UploadDetail Upload, TabularFile File)> OpenAsync(TenantScope scope, int uploadId)
    {
        var upload = await Uploads.GetAsync(scope, uploadId);
        Assert.NotNull(upload);
        var file = await Uploads.ReadFileAsync(scope, upload!);
        Assert.True(file.Ok, file.Error);
        return (upload, file.Value!);
    }

    [Fact]
    public async Task La_pantalla_sugiere_columnas_y_marca_las_personales()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (upload, file) = await OpenAsync(AnaInA, created.UploadId);

        var editor = await Mappings.GetEditorAsync(AnaInA, upload, file);

        Assert.True(editor.Ok, editor.Error);
        Assert.Equal("Check in", editor.Value!.Suggested.ColumnFor(CanonicalFields.CheckIn));
        Assert.Equal("Código de reserva", editor.Value.Suggested.ColumnFor(CanonicalFields.ReservationId));
        Assert.Contains("Email del huésped", editor.Value.PersonalColumns);
        Assert.Contains("Confirmada", editor.Value.StatusValues);

        var preview = await Mappings.PreviewAsync(file, editor.Value.Suggested);
        Assert.Single(preview.Rows);
        Assert.Equal("confirmed", preview.Rows[0].StatusCode);
    }

    [Fact]
    public async Task Sin_columna_de_numero_de_reserva_el_mapeo_no_se_guarda()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, created.UploadId);
        var mapping = TestFiles.CustomMapping();
        mapping.Columns.Remove(CanonicalFields.ReservationId);

        var result = await Mappings.SaveAsync(AnaInA, created.UploadId, file, new MappingSaveInput(null, "TEST Formato", mapping));

        Assert.False(result.Ok);
        Assert.Equal(MappingValidator.MissingSourceIdMessage, result.Error);
        Assert.Equal(UploadStatus.RequiresMapping, await StatusAsync(created.UploadId));
        Assert.Equal(0, await CountAsync("SELECT COUNT(*) FROM ops.import_mapping WHERE name = N'TEST Formato';"));
    }

    [Fact]
    public async Task Una_columna_con_datos_personales_no_se_puede_asignar()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, created.UploadId);
        var mapping = TestFiles.CustomMapping();
        mapping.Columns[CanonicalFields.GuestCity] = "Email del huésped";

        var result = await Mappings.SaveAsync(AnaInA, created.UploadId, file, new MappingSaveInput(null, "TEST Formato", mapping));

        Assert.False(result.Ok);
        Assert.Contains("datos personales", result.Error);
    }

    [Fact]
    public async Task Guardar_un_mapeo_deja_la_carga_lista_para_confirmar_y_el_formato_se_reconoce_despues()
    {
        var first = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, first.UploadId);

        var saved = await Mappings.SaveAsync(AnaInA, first.UploadId, file, new MappingSaveInput(null, "TEST Formato", TestFiles.CustomMapping()));

        Assert.True(saved.Ok, saved.Error);
        var detail = await Uploads.GetAsync(AnaInA, first.UploadId);
        Assert.Equal(UploadStatus.RequiresConfirmation, detail!.StatusCode);
        Assert.Equal(saved.Value, detail.MappingVersionId);
        Assert.Equal("airbnb", detail.SourceSystemCode);
        Assert.Equal(AnaId, await TestDb.OwnerScalarAsync<int>(
            "SELECT approved_by_user_account_id FROM ops.mapping_version WHERE mapping_version_id = @id;", new { id = saved.Value }));
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.audit_event WHERE action = 'mapping.version_created' AND actor_user_account_id = @ana AND resource_id = @id;",
            new { ana = AnaId, id = detail.ImportMappingId!.Value.ToString() }));

        var second = await UploadAsync(CarlaInA, TestFiles.CustomCsv(Sample with { Id = "TEST-2" }));
        Assert.Equal(UploadStatus.RequiresConfirmation, second.StatusCode);
        Assert.Equal(saved.Value, (await Uploads.GetAsync(CarlaInA, second.UploadId))!.MappingVersionId);
    }

    [Fact]
    public async Task Corregir_un_mapeo_crea_una_version_nueva_sin_tocar_las_cargas_anteriores()
    {
        var first = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, first.UploadId);
        var v1 = await Mappings.SaveAsync(AnaInA, first.UploadId, file, new MappingSaveInput(null, "TEST Formato", TestFiles.CustomMapping()));
        var mappingId = (await Uploads.GetAsync(AnaInA, first.UploadId))!.ImportMappingId!.Value;

        var second = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample with { Id = "TEST-2" }));
        var corrected = TestFiles.CustomMapping();
        corrected.DecimalSeparator = ".";
        var v2 = await Mappings.SaveAsync(AnaInA, second.UploadId, file, new MappingSaveInput(mappingId, null, corrected));

        Assert.True(v2.Ok, v2.Error);
        Assert.NotEqual(v1.Value, v2.Value);
        Assert.Equal(v1.Value, (await Uploads.GetAsync(AnaInA, first.UploadId))!.MappingVersionId);
        Assert.Equal(2, (await Uploads.GetAsync(AnaInA, second.UploadId))!.MappingVersionNumber);
        Assert.Equal(".", (await Mappings.GetVersionAsync(AnaInA, v2.Value))!.DecimalSeparator);
    }

    [Fact]
    public async Task Un_mapeo_desactivado_deja_de_reconocerse()
    {
        var first = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, first.UploadId);
        await Mappings.SaveAsync(AnaInA, first.UploadId, file, new MappingSaveInput(null, "TEST Formato", TestFiles.CustomMapping()));
        var mappingId = (await Uploads.GetAsync(AnaInA, first.UploadId))!.ImportMappingId!.Value;

        Assert.True((await Mappings.SetActiveAsync(AnaInA, mappingId, active: false)).Ok);
        var second = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));

        Assert.Equal(UploadStatus.RequiresMapping, second.StatusCode);
        Assert.Contains(await Mappings.ListAsync(AnaInA), m => m.ImportMappingId == mappingId && !m.IsActive);
        Assert.Equal(1, await CountAsync(
            "SELECT COUNT(*) FROM ops.audit_event WHERE action = 'mapping.deactivated' AND resource_id = @id;", new { id = mappingId.ToString() }));
    }

    [Fact]
    public async Task Un_miembro_no_puede_guardar_ni_desactivar_mapeos()
    {
        var created = await UploadAsync(CarlaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(CarlaInA, created.UploadId);

        var result = await Mappings.SaveAsync(CarlaInA, created.UploadId, file, new MappingSaveInput(null, "TEST Formato", TestFiles.CustomMapping()));

        Assert.False(result.Ok);
        Assert.Equal(MappingService.AdminOnlyMessage, result.Error);
        Assert.Equal(UploadStatus.RequiresMapping, await StatusAsync(created.UploadId));
        var seedMapping = await TestDb.OwnerScalarAsync<int>("SELECT import_mapping_id FROM ops.import_mapping WHERE tenant_id = @a AND name = N'Export Airbnb';", new { a = A });
        Assert.False((await Mappings.SetActiveAsync(CarlaInA, seedMapping, active: false)).Ok);
    }

    [Fact]
    public async Task Los_mapeos_de_otro_cliente_no_existen()
    {
        var created = await UploadAsync(AnaInA, TestFiles.CustomCsv(Sample));
        var (_, file) = await OpenAsync(AnaInA, created.UploadId);
        var bMapping = await TestDb.OwnerScalarAsync<int>("SELECT import_mapping_id FROM ops.import_mapping WHERE tenant_id = @b AND name = N'Export Booking';", new { b = B });

        var result = await Mappings.SaveAsync(AnaInA, created.UploadId, file, new MappingSaveInput(bMapping, null, TestFiles.CustomMapping()));

        Assert.False(result.Ok);
        Assert.DoesNotContain(await Mappings.ListAsync(AnaInA), m => m.ImportMappingId == bMapping);
        Assert.False((await Mappings.SetActiveAsync(AnaInA, bMapping, active: false)).Ok);
    }
}
