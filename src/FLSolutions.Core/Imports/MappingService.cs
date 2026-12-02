using System.Text.Json;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using FLSolutions.Core.Tenancy;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Imports;

public sealed record MappingVersionRow(int MappingVersionId, int ImportMappingId, int VersionNumber, string ColumnMap, DateTime CreatedAtUtc);

public sealed record MappingListItem(
    int ImportMappingId, string Name, string SourceSystemCode, string SourceName, bool IsActive,
    int? LatestVersion, DateTime? LatestApprovedAtUtc, int Uploads);

public sealed record MappingOption(int ImportMappingId, string Name, bool IsActive);

/// <summary>Lo que necesita la pantalla de mapeo: el archivo, la propuesta y los valores a traducir.</summary>
public sealed record MappingEditor(
    TabularFile File,
    MappingDefinition Suggested,
    int? CurrentMappingId,
    IReadOnlyList<string> PersonalColumns,
    IReadOnlyList<string> StatusValues,
    IReadOnlyList<string> ChannelValues,
    IReadOnlyList<MappingOption> Mappings);

public sealed record MappingPreview(IReadOnlyList<StagingRow> Rows, IReadOnlyList<ParseError> Errors, IReadOnlyList<string> Problems)
{
    public bool IsValid => Problems.Count == 0;
}

/// <summary>Guardar un mapeo: como uno nuevo (con nombre) o como versión nueva de uno existente.</summary>
public sealed record MappingSaveInput(int? ExistingMappingId, string? NewName, MappingDefinition Mapping);

public interface IMappingService
{
    Task<OpResult<MappingEditor>> GetEditorAsync(TenantScope scope, UploadDetail upload, TabularFile file, CancellationToken ct = default);
    Task<MappingPreview> PreviewAsync(TabularFile file, MappingDefinition mapping, CancellationToken ct = default);

    /// <summary>
    /// Solo administradores. Valida, crea el mapeo o la versión nueva (inmutable) y deja la carga en
    /// "requiere confirmación" con esa versión, todo en una transacción.
    /// </summary>
    Task<OpResult<int>> SaveAsync(TenantScope scope, int uploadId, TabularFile file, MappingSaveInput input, CancellationToken ct = default);

    Task<IReadOnlyList<MappingListItem>> ListAsync(TenantScope scope, CancellationToken ct = default);
    Task<OpResult> SetActiveAsync(TenantScope scope, int importMappingId, bool active, CancellationToken ct = default);

    /// <summary>La versión de mapeo con la que se lee una carga.</summary>
    Task<MappingDefinition?> GetVersionAsync(TenantScope scope, int mappingVersionId, CancellationToken ct = default);

    Task<IReadOnlyList<(string Code, string Name)>> ListSourceSystemsAsync(CancellationToken ct = default);
}

/// <summary>Consultas de mapeos que comparten el portal y el proceso en segundo plano.</summary>
public static class MappingStore
{
    public static MappingDefinition? TryParse(string columnMap)
    {
        try { return MappingDefinition.FromJson(columnMap); }
        catch (JsonException) { return null; }
    }

    /// <summary>Última versión de cada mapeo activo del tenant de la sesión.</summary>
    public static async Task<IReadOnlyList<MappingVersionRow>> ListLatestActiveVersionsAsync(SqlConnection db, SqlTransaction? tx, CancellationToken ct)
        => (await db.QueryAsync<MappingVersionRow>(new CommandDefinition(
            """
            SELECT v.mapping_version_id AS MappingVersionId, v.import_mapping_id AS ImportMappingId, v.version_number AS VersionNumber,
                   v.column_map AS ColumnMap, v.created_at_utc AS CreatedAtUtc
            FROM ops.import_mapping AS m
            CROSS APPLY (SELECT TOP (1) * FROM ops.mapping_version AS x
                         WHERE x.tenant_id = m.tenant_id AND x.import_mapping_id = m.import_mapping_id
                         ORDER BY x.version_number DESC) AS v
            WHERE m.is_active = 1;
            """, transaction: tx, cancellationToken: ct))).ToList();

    public static Task<string?> GetColumnMapAsync(SqlConnection db, SqlTransaction? tx, int mappingVersionId, CancellationToken ct)
        => db.QuerySingleOrDefaultAsync<string?>(new CommandDefinition(
            "SELECT column_map FROM ops.mapping_version WHERE mapping_version_id = @mappingVersionId;",
            new { mappingVersionId }, tx, cancellationToken: ct));

    /// <summary>
    /// Versión del mapeo "Plantilla FL" del cliente, creándolo si hace falta. Si la plantilla cambió desde la última
    /// versión guardada, se agrega una versión nueva.
    /// </summary>
    public static async Task<int> EnsureTemplateVersionAsync(SqlConnection db, SqlTransaction tx, TenantScope scope, MappingDefinition template, CancellationToken ct)
    {
        var json = template.ToJson();
        var mappingId = await db.ExecuteScalarAsync<int?>(new CommandDefinition(
            """
            SELECT import_mapping_id FROM ops.import_mapping WITH (UPDLOCK, HOLDLOCK)
            WHERE tenant_id = @tenantId AND source_system_code = @source AND name = @name;
            """, new { tenantId = scope.TenantId, source = template.DefaultSourceSystem, name = FlTemplate.MappingName }, tx, cancellationToken: ct));

        if (mappingId is null)
        {
            mappingId = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                """
                INSERT INTO ops.import_mapping (tenant_id, source_system_code, name)
                VALUES (@tenantId, @source, @name);
                SELECT CAST(SCOPE_IDENTITY() AS INT);
                """, new { tenantId = scope.TenantId, source = template.DefaultSourceSystem, name = FlTemplate.MappingName }, tx, cancellationToken: ct));
        }

        var latest = await db.QuerySingleOrDefaultAsync<(int Id, string ColumnMap)?>(new CommandDefinition(
            """
            SELECT TOP (1) mapping_version_id, column_map FROM ops.mapping_version
            WHERE tenant_id = @tenantId AND import_mapping_id = @mappingId
            ORDER BY version_number DESC;
            """, new { tenantId = scope.TenantId, mappingId }, tx, cancellationToken: ct));

        if (latest is { } row && row.ColumnMap == json) return row.Id;

        // La plantilla es de FL: no tiene un administrador del cliente que la apruebe.
        return await InsertVersionAsync(db, tx, scope.TenantId, mappingId.Value, template, approvedBy: null, ct);
    }

    public static Task<int> InsertVersionAsync(SqlConnection db, SqlTransaction tx, int tenantId, int mappingId, MappingDefinition mapping, int? approvedBy, CancellationToken ct)
        => db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            INSERT INTO ops.mapping_version (tenant_id, import_mapping_id, version_number, source_id_column, column_map, approved_by_user_account_id, approved_at_utc)
            SELECT @tenantId, @mappingId, COALESCE(MAX(version_number), 0) + 1, @sourceIdColumn, @columnMap, @approvedBy, SYSUTCDATETIME()
            FROM ops.mapping_version WITH (UPDLOCK, HOLDLOCK)
            WHERE tenant_id = @tenantId AND import_mapping_id = @mappingId;
            SELECT CAST(SCOPE_IDENTITY() AS INT);
            """,
            new
            {
                tenantId, mappingId, approvedBy,
                sourceIdColumn = mapping.ColumnFor(CanonicalFields.ReservationId),
                columnMap = mapping.ToJson(),
            }, tx, cancellationToken: ct));
}

/// <summary>Países y rangos etarios para convertir filas (catálogos globales).</summary>
public static class ConversionCatalogLoader
{
    public static async Task<ConversionCatalogs> LoadAsync(SqlConnection db, SqlTransaction? tx, CancellationToken ct)
    {
        var countries = await db.QueryAsync<(string Code, string Name)>(new CommandDefinition(
            "SELECT country_code, name FROM analytics.country;", transaction: tx, cancellationToken: ct));
        var bands = await db.QueryAsync<(string Code, byte MinAge, byte? MaxAge)>(new CommandDefinition(
            "SELECT age_band_code, min_age, max_age FROM analytics.age_band;", transaction: tx, cancellationToken: ct));
        return ConversionCatalogs.Create(countries, bands.Select(b => new AgeBand(b.Code, b.MinAge, b.MaxAge)));
    }
}

public sealed class MappingService(IDbSessionFactory sessions) : IMappingService
{
    public const int PreviewRows = 10;
    public const string AdminOnlyMessage = "Solo un administrador puede definir el formato de un archivo.";

    public async Task<OpResult<MappingEditor>> GetEditorAsync(TenantScope scope, UploadDetail upload, TabularFile file, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;

        var mappings = (await db.QueryAsync<MappingOption>(new CommandDefinition(
            "SELECT import_mapping_id AS ImportMappingId, name AS Name, is_active AS IsActive FROM ops.import_mapping ORDER BY is_active DESC, name;",
            cancellationToken: ct))).ToList();

        // Si la carga ya tiene un mapeo (se está corrigiendo), se parte de él; si no, de la sugerencia por nombres.
        MappingDefinition suggested;
        if (upload.MappingVersionId is { } versionId
            && await MappingStore.GetColumnMapAsync(db, null, versionId, ct) is { } json
            && MappingStore.TryParse(json) is { } current
            && current.Columns.Count > 0)
            suggested = current;
        else
            suggested = MappingSuggester.Suggest(file, await DefaultCurrencyAsync(db, ct));

        suggested.HeaderSignature = TextNormalizer.HeaderSignature(file.Headers);

        var status = suggested.ColumnFor(CanonicalFields.Status);
        var channel = suggested.ColumnFor(CanonicalFields.Channel);
        return OpResult<MappingEditor>.Success(new MappingEditor(
            file,
            suggested,
            upload.ImportMappingId,
            file.Headers.Where(PersonalData.IsPersonal).ToList(),
            status is null ? [] : file.DistinctValues(status),
            channel is null ? [] : file.DistinctValues(channel),
            mappings));
    }

    /// <summary>Moneda por defecto sugerida: la de la única moneda de las propiedades activas, si hay una sola.</summary>
    private static async Task<string?> DefaultCurrencyAsync(SqlConnection db, CancellationToken ct)
    {
        var currencies = (await db.QueryAsync<string>(new CommandDefinition(
            "SELECT DISTINCT currency FROM ops.property WHERE status_code = 'active';", cancellationToken: ct))).ToList();
        return currencies.Count == 1 ? currencies[0] : null;
    }

    public async Task<MappingPreview> PreviewAsync(TabularFile file, MappingDefinition mapping, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        var catalogs = await ConversionCatalogLoader.LoadAsync(session.Connection, null, ct);
        var sources = (await ListSourceSystemsAsync(session.Connection, ct)).Select(s => s.Code).ToList();

        var problems = MappingValidator.Validate(mapping, file, sources);
        var converted = RowConverter.Convert(file, mapping, catalogs, PreviewRows);
        return new MappingPreview(converted.Rows, converted.Errors, problems);
    }

    public async Task<OpResult<int>> SaveAsync(TenantScope scope, int uploadId, TabularFile file, MappingSaveInput input, CancellationToken ct = default)
    {
        var mapping = input.Mapping;
        mapping.HeaderSignature = TextNormalizer.HeaderSignature(file.Headers);
        var name = input.NewName?.Trim();

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;

        var sources = (await ListSourceSystemsAsync(db, ct)).Select(s => s.Code).ToList();
        var problems = MappingValidator.Validate(mapping, file, sources);
        if (problems.Count > 0) return OpResult<int>.Fail(problems[0]);
        if (input.ExistingMappingId is null && string.IsNullOrEmpty(name))
            return OpResult<int>.Fail("Poné un nombre para este formato (por ejemplo «Export Airbnb»).");
        if (name is { Length: > 100 }) return OpResult<int>.Fail("El nombre puede tener hasta 100 caracteres.");

        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        if (!await IsAdminAsync(db, tx, scope, ct)) return OpResult<int>.Fail(AdminOnlyMessage);

        var upload = await UploadService.GetAsync(db, tx, scope, uploadId, ct);
        if (upload is null) return OpResult<int>.Fail(UploadService.NotFoundMessage);
        if (!UploadStatus.IsBeforeProcessing(upload.StatusCode))
            return OpResult<int>.Fail("Esta carga ya se está procesando o terminó: su formato no se puede cambiar.");

        int mappingId;
        if (input.ExistingMappingId is { } existing)
        {
            var found = await db.ExecuteScalarAsync<int?>(new CommandDefinition(
                "SELECT import_mapping_id FROM ops.import_mapping WHERE tenant_id = @tenantId AND import_mapping_id = @existing;",
                new { tenantId = scope.TenantId, existing }, tx, cancellationToken: ct));
            if (found is null) return OpResult<int>.Fail("El formato elegido no existe.");
            mappingId = found.Value;
            await db.ExecuteAsync(new CommandDefinition(
                "UPDATE ops.import_mapping SET is_active = 1 WHERE tenant_id = @tenantId AND import_mapping_id = @mappingId AND is_active = 0;",
                new { tenantId = scope.TenantId, mappingId }, tx, cancellationToken: ct));
        }
        else
        {
            try
            {
                mappingId = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                    """
                    INSERT INTO ops.import_mapping (tenant_id, source_system_code, name)
                    VALUES (@tenantId, @source, @name);
                    SELECT CAST(SCOPE_IDENTITY() AS INT);
                    """, new { tenantId = scope.TenantId, source = mapping.DefaultSourceSystem, name }, tx, cancellationToken: ct));
            }
            catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
            {
                return OpResult<int>.Fail("Ya hay un formato con ese nombre para ese canal. Elegilo de la lista para guardar una versión nueva.");
            }
        }

        var versionId = await MappingStore.InsertVersionAsync(db, tx, scope.TenantId, mappingId, mapping, scope.UserAccountId, ct);

        var changed = await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.upload_batch
            SET mapping_version_id = @versionId, source_system_code = @source, status_code = 'requires_confirmation',
                status_changed_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId AND upload_id = @uploadId
              AND (status_code = 'requires_mapping' OR status_code = 'requires_confirmation');
            """, new { tenantId = scope.TenantId, uploadId, versionId, source = mapping.DefaultSourceSystem }, tx, cancellationToken: ct));
        if (changed != 1) return OpResult<int>.Fail("Esta carga ya se está procesando o terminó: su formato no se puede cambiar.");

        await Audit.WriteAsync(db, tx, scope, "mapping.version_created", "import_mapping", mappingId,
            new { mapping_version_id = versionId, upload_id = uploadId }, ct);

        await tx.CommitAsync(ct);
        return OpResult<int>.Success(versionId);
    }

    private static async Task<bool> IsAdminAsync(SqlConnection db, SqlTransaction tx, TenantScope scope, CancellationToken ct)
        => await db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            SELECT COUNT(*) FROM ops.tenant_membership
            WHERE tenant_id = @tenantId AND user_account_id = @userId AND role_code = 'admin' AND status_code = 'active';
            """, new { tenantId = scope.TenantId, userId = scope.UserAccountId }, tx, cancellationToken: ct)) == 1;

    public async Task<IReadOnlyList<MappingListItem>> ListAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<MappingListItem>(new CommandDefinition(
            """
            SELECT m.import_mapping_id AS ImportMappingId, m.name AS Name, m.source_system_code AS SourceSystemCode, s.name AS SourceName,
                   m.is_active AS IsActive, v.version_number AS LatestVersion, v.approved_at_utc AS LatestApprovedAtUtc,
                   (SELECT COUNT(*) FROM ops.upload_batch AS b
                    INNER JOIN ops.mapping_version AS x ON x.tenant_id = b.tenant_id AND x.mapping_version_id = b.mapping_version_id
                    WHERE x.tenant_id = m.tenant_id AND x.import_mapping_id = m.import_mapping_id) AS Uploads
            FROM ops.import_mapping AS m
            INNER JOIN ops.source_system AS s ON s.source_system_code = m.source_system_code
            OUTER APPLY (SELECT TOP (1) version_number, approved_at_utc FROM ops.mapping_version AS y
                         WHERE y.tenant_id = m.tenant_id AND y.import_mapping_id = m.import_mapping_id
                         ORDER BY y.version_number DESC) AS v
            WHERE m.tenant_id = @tenantId
            ORDER BY m.is_active DESC, m.name;
            """, new { tenantId = scope.TenantId }, cancellationToken: ct))).ToList();
    }

    public async Task<OpResult> SetActiveAsync(TenantScope scope, int importMappingId, bool active, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        if (!await IsAdminAsync(db, tx, scope, ct)) return OpResult.Fail(AdminOnlyMessage);

        var changed = await db.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.import_mapping SET is_active = @active WHERE tenant_id = @tenantId AND import_mapping_id = @importMappingId;",
            new { tenantId = scope.TenantId, importMappingId, active }, tx, cancellationToken: ct));
        if (changed != 1) return OpResult.Fail("El formato no existe.");

        await Audit.WriteAsync(db, tx, scope, active ? "mapping.activated" : "mapping.deactivated", "import_mapping", importMappingId, null, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    public async Task<MappingDefinition?> GetVersionAsync(TenantScope scope, int mappingVersionId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var json = await MappingStore.GetColumnMapAsync(session.Connection, null, mappingVersionId, ct);
        return json is null ? null : MappingStore.TryParse(json);
    }

    public async Task<IReadOnlyList<(string Code, string Name)>> ListSourceSystemsAsync(CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        return await ListSourceSystemsAsync(session.Connection, ct);
    }

    private static async Task<IReadOnlyList<(string Code, string Name)>> ListSourceSystemsAsync(SqlConnection db, CancellationToken ct)
        => (await db.QueryAsync<(string Code, string Name)>(new CommandDefinition(
            "SELECT source_system_code, name FROM ops.source_system ORDER BY name;", cancellationToken: ct))).ToList();
}
