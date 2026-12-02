using System.Security.Cryptography;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using FLSolutions.Core.Files;
using FLSolutions.Core.Tenancy;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Imports;

/// <summary>Códigos de estado de una carga (catálogo <c>ops.upload_status</c>).</summary>
public static class UploadStatus
{
    public const string Received = "received";
    public const string RequiresMapping = "requires_mapping";
    public const string RequiresConfirmation = "requires_confirmation";
    public const string Validating = "validating";
    public const string ReadyToImport = "ready_to_import";
    public const string Processing = "processing";
    public const string CompletedWithWarnings = "completed_with_warnings";
    public const string Completed = "completed";
    public const string Failed = "failed";
    public const string Cancelled = "cancelled";

    /// <summary>Estados en los que la carga todavía no se procesó: se puede mapear o cancelar.</summary>
    public static bool IsBeforeProcessing(string status) => status is RequiresMapping or RequiresConfirmation;
}

/// <summary>Grupos de estados que ve el cliente (columna <c>ui_group</c> del catálogo).</summary>
public static class UploadGroups
{
    public const string Processing = "processing";
    public const string NeedsReview = "needs_review";
    public const string Completed = "completed";
    public const string WithErrors = "with_errors";
    public const string Cancelled = "cancelled";

    public static string Name(string group) => group switch
    {
        Processing => "Procesando",
        NeedsReview => "Necesita tu revisión",
        Completed => "Completada",
        WithErrors => "Con errores",
        Cancelled => "Cancelada",
        _ => group,
    };
}

public sealed record UploadSummary(
    int UploadId, string FileName, string StatusCode, string StatusName, string UiGroup, DateTime CreatedAtUtc,
    string UploadedByEmail, int? RowsRead, int? RowsAccepted, int? RowsRejected, int? RowsDuplicated)
{
    public string GroupName => UploadGroups.Name(UiGroup);
}

public sealed record UploadDetail(
    int UploadId, string FileName, string StatusCode, string StatusName, string UiGroup, DateTime CreatedAtUtc,
    DateTime? CompletedAtUtc, int UploadedByUserId, string UploadedByEmail, string SourceSystemCode, string SourceName,
    int? MappingVersionId, int? ImportMappingId, string? MappingName, int? MappingVersionNumber,
    string? ErrorCode, string? ErrorMessage, string? ErrorSuggestedAction,
    int? RowsRead, int? RowsAccepted, int? RowsRejected, int? RowsDuplicated, string BlobPath)
{
    public string GroupName => UploadGroups.Name(UiGroup);
    public bool IsProcessing => UiGroup == UploadGroups.Processing;
    public bool CanCancel => UploadStatus.IsBeforeProcessing(StatusCode);
    public bool CanConfirm => StatusCode == UploadStatus.RequiresConfirmation && MappingVersionId is not null;
    public bool IsCompleted => StatusCode is UploadStatus.Completed or UploadStatus.CompletedWithWarnings;
}

public sealed record UploadRowError(int SourceRowNumber, string? ColumnName, string ErrorCode, string Message, string? SuggestedAction);

public sealed record IdenticalUpload(int UploadId, string FileName, DateTime CompletedAtUtc);

/// <summary>Lo que el cliente ve de su carga recién subida.</summary>
public sealed record UploadCreated(int UploadId, string StatusCode);

public interface IUploadService
{
    /// <summary>
    /// Guarda el archivo, registra la carga y reconoce el formato: queda en "requiere confirmación" (formato conocido),
    /// "requiere mapeo" (formato nuevo) o fallida con <c>invalid_file</c> (no se pudo leer).
    /// Un formato o tamaño no admitido se rechaza sin crear la carga.
    /// </summary>
    Task<OpResult<UploadCreated>> CreateAsync(TenantScope scope, string fileName, Stream content, CancellationToken ct = default);

    Task<IReadOnlyList<UploadSummary>> ListAsync(TenantScope scope, CancellationToken ct = default);
    Task<UploadDetail?> GetAsync(TenantScope scope, int uploadId, CancellationToken ct = default);
    Task<IReadOnlyList<UploadRowError>> ListErrorsAsync(TenantScope scope, int uploadId, CancellationToken ct = default);

    /// <summary>Una carga completada del mismo cliente con exactamente el mismo archivo, si la hay.</summary>
    Task<IdenticalUpload?> FindIdenticalCompletedAsync(TenantScope scope, int uploadId, CancellationToken ct = default);

    /// <summary>Vuelve a leer el archivo de la carga (para la vista previa del mapeo y de la confirmación).</summary>
    Task<OpResult<TabularFile>> ReadFileAsync(TenantScope scope, UploadDetail upload, CancellationToken ct = default);

    Task<OpResult> ConfirmAsync(TenantScope scope, int uploadId, CancellationToken ct = default);
    Task<OpResult> CancelAsync(TenantScope scope, bool isAdmin, int uploadId, CancellationToken ct = default);
}

public sealed class UploadService(IDbSessionFactory sessions, IFileStore files) : IUploadService
{
    public const string TooLargeMessage = "El archivo pesa más de 10 MB. Dividilo en partes más chicas y subilas por separado.";
    public const string NotFoundMessage = "La carga no existe.";

    public async Task<OpResult<UploadCreated>> CreateAsync(TenantScope scope, string fileName, Stream content, CancellationToken ct = default)
    {
        var extension = Path.GetExtension(fileName).ToLowerInvariant();
        if (extension is not (".csv" or ".xlsx"))
        {
            // El lector tiene el mensaje que dice qué hacer con un .xls o con otro formato.
            var rejected = TabularReader.Read(Stream.Null, fileName);
            return OpResult<UploadCreated>.Fail(rejected.Error ?? "Solo aceptamos archivos .csv o .xlsx.");
        }

        // Se copia a memoria con el tope + 1 byte: así se sabe si se pasó sin leer de más.
        using var buffer = new MemoryStream();
        var chunk = new byte[81920];
        int read;
        while ((read = await content.ReadAsync(chunk, ct)) > 0)
        {
            buffer.Write(chunk, 0, read);
            if (buffer.Length > TabularReader.MaxFileBytes) return OpResult<UploadCreated>.Fail(TooLargeMessage);
        }

        if (buffer.Length == 0) return OpResult<UploadCreated>.Fail("El archivo está vacío.");

        var bytes = buffer.ToArray();
        var hash = SHA256.HashData(bytes);
        var parsed = TabularReader.Read(new MemoryStream(bytes, writable: false), fileName);

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        var uploadId = await db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            INSERT INTO ops.upload_batch (tenant_id, source_system_code, uploaded_by_user_account_id, file_name, blob_path, file_hash, file_size_bytes, status_code)
            VALUES (@tenantId, 'spreadsheet', @userId, @fileName, N'-', @hash, @size, 'received');
            SELECT CAST(SCOPE_IDENTITY() AS INT);
            """,
            new { tenantId = scope.TenantId, userId = scope.UserAccountId, fileName = Path.GetFileName(fileName), hash, size = (long)bytes.Length },
            tx, cancellationToken: ct));

        var path = UploadPaths.For(scope.TenantId, uploadId, fileName);
        await files.SaveAsync(path, new MemoryStream(bytes, writable: false), ct);

        string status;
        int? mappingVersionId = null;
        string sourceSystem = "spreadsheet";
        string? errorCode = null;

        if (!parsed.Ok)
        {
            status = UploadStatus.Failed;
            errorCode = "invalid_file";
        }
        else if (await RecognizeAsync(db, tx, scope, parsed.Value!, ct) is { } recognized)
        {
            status = UploadStatus.RequiresConfirmation;
            mappingVersionId = recognized.MappingVersionId;
            sourceSystem = recognized.SourceSystemCode;
        }
        else
        {
            status = UploadStatus.RequiresMapping;
        }

        await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.upload_batch
            SET blob_path = @path, status_code = @status, mapping_version_id = @mappingVersionId, source_system_code = @sourceSystem,
                error_code = @errorCode, rows_read = @rowsRead, status_changed_at_utc = SYSUTCDATETIME(),
                completed_at_utc = CASE WHEN @status = 'failed' THEN SYSUTCDATETIME() END
            WHERE upload_id = @uploadId;
            """,
            new { path, status, mappingVersionId, sourceSystem, errorCode, rowsRead = parsed.Ok ? parsed.Value!.Rows.Count : (int?)null, uploadId },
            tx, cancellationToken: ct));

        await tx.CommitAsync(ct);

        return parsed.Ok
            ? OpResult<UploadCreated>.Success(new UploadCreated(uploadId, status))
            : OpResult<UploadCreated>.Fail(parsed.Error!);
    }

    private sealed record Recognized(int MappingVersionId, string SourceSystemCode);

    /// <summary>
    /// Plantilla de FL o la última versión de un mapeo activo con los mismos encabezados (D4). La plantilla se guarda
    /// como mapeo del cliente la primera vez que se usa, porque la carga apunta a una versión del cliente.
    /// </summary>
    private static async Task<Recognized?> RecognizeAsync(SqlConnection db, SqlTransaction tx, TenantScope scope, TabularFile file, CancellationToken ct)
    {
        if (FlTemplate.Matches(file))
        {
            var template = FlTemplate.Mapping();
            var id = await MappingStore.EnsureTemplateVersionAsync(db, tx, scope, template, ct);
            return new Recognized(id, template.DefaultSourceSystem);
        }

        var signature = TextNormalizer.HeaderSignature(file.Headers);
        var latest = await MappingStore.ListLatestActiveVersionsAsync(db, tx, ct);
        var match = latest
            .Select(v => (Version: v, Mapping: MappingStore.TryParse(v.ColumnMap)))
            .Where(x => x.Mapping is not null && x.Mapping.HeaderSignature.Length > 0 && x.Mapping.HeaderSignature == signature)
            .OrderByDescending(x => x.Version.CreatedAtUtc)
            .FirstOrDefault();

        return match.Mapping is null ? null : new Recognized(match.Version.MappingVersionId, match.Mapping.DefaultSourceSystem);
    }

    public async Task<IReadOnlyList<UploadSummary>> ListAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<UploadSummary>(new CommandDefinition(
            """
            SELECT TOP (200) b.upload_id AS UploadId, b.file_name AS FileName, b.status_code AS StatusCode, s.name AS StatusName,
                   s.ui_group AS UiGroup, b.created_at_utc AS CreatedAtUtc, u.email AS UploadedByEmail,
                   b.rows_read AS RowsRead, b.rows_accepted AS RowsAccepted, b.rows_rejected AS RowsRejected, b.rows_duplicated AS RowsDuplicated
            FROM ops.upload_batch AS b
            INNER JOIN ops.upload_status AS s ON s.status_code = b.status_code
            INNER JOIN ops.user_account AS u ON u.user_account_id = b.uploaded_by_user_account_id
            WHERE b.tenant_id = @tenantId
            ORDER BY b.created_at_utc DESC, b.upload_id DESC;
            """, new { tenantId = scope.TenantId }, cancellationToken: ct))).ToList();
    }

    public async Task<UploadDetail?> GetAsync(TenantScope scope, int uploadId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return await GetAsync(session.Connection, null, scope, uploadId, ct);
    }

    internal static Task<UploadDetail?> GetAsync(SqlConnection db, SqlTransaction? tx, TenantScope scope, int uploadId, CancellationToken ct)
        => db.QuerySingleOrDefaultAsync<UploadDetail>(new CommandDefinition(
            """
            SELECT b.upload_id AS UploadId, b.file_name AS FileName, b.status_code AS StatusCode, s.name AS StatusName, s.ui_group AS UiGroup,
                   b.created_at_utc AS CreatedAtUtc, b.completed_at_utc AS CompletedAtUtc,
                   b.uploaded_by_user_account_id AS UploadedByUserId, u.email AS UploadedByEmail,
                   b.source_system_code AS SourceSystemCode, ss.name AS SourceName,
                   b.mapping_version_id AS MappingVersionId, m.import_mapping_id AS ImportMappingId, m.name AS MappingName, v.version_number AS MappingVersionNumber,
                   b.error_code AS ErrorCode, e.default_message AS ErrorMessage, e.suggested_action AS ErrorSuggestedAction,
                   b.rows_read AS RowsRead, b.rows_accepted AS RowsAccepted, b.rows_rejected AS RowsRejected, b.rows_duplicated AS RowsDuplicated,
                   b.blob_path AS BlobPath
            FROM ops.upload_batch AS b
            INNER JOIN ops.upload_status AS s ON s.status_code = b.status_code
            INNER JOIN ops.source_system AS ss ON ss.source_system_code = b.source_system_code
            INNER JOIN ops.user_account AS u ON u.user_account_id = b.uploaded_by_user_account_id
            LEFT JOIN ops.mapping_version AS v ON v.tenant_id = b.tenant_id AND v.mapping_version_id = b.mapping_version_id
            LEFT JOIN ops.import_mapping AS m ON m.tenant_id = v.tenant_id AND m.import_mapping_id = v.import_mapping_id
            LEFT JOIN ops.upload_error_code AS e ON e.error_code = b.error_code
            WHERE b.tenant_id = @tenantId AND b.upload_id = @uploadId;
            """, new { tenantId = scope.TenantId, uploadId }, tx, cancellationToken: ct));

    public async Task<IReadOnlyList<UploadRowError>> ListErrorsAsync(TenantScope scope, int uploadId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<UploadRowError>(new CommandDefinition(
            """
            SELECT TOP (1000) source_row_number AS SourceRowNumber, NULLIF(column_name, N'') AS ColumnName, error_code AS ErrorCode,
                   message AS Message, suggested_action AS SuggestedAction
            FROM ops.upload_row_error
            WHERE tenant_id = @tenantId AND upload_id = @uploadId
            ORDER BY source_row_number, column_name;
            """, new { tenantId = scope.TenantId, uploadId }, cancellationToken: ct))).ToList();
    }

    public async Task<IdenticalUpload?> FindIdenticalCompletedAsync(TenantScope scope, int uploadId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return await session.Connection.QueryFirstOrDefaultAsync<IdenticalUpload>(new CommandDefinition(
            """
            SELECT TOP (1) o.upload_id AS UploadId, o.file_name AS FileName, o.completed_at_utc AS CompletedAtUtc
            FROM ops.upload_batch AS b
            INNER JOIN ops.upload_batch AS o ON o.tenant_id = b.tenant_id AND o.file_hash = b.file_hash AND o.upload_id <> b.upload_id
            WHERE b.tenant_id = @tenantId AND b.upload_id = @uploadId
              AND (o.status_code = 'completed' OR o.status_code = 'completed_with_warnings')
              AND o.completed_at_utc IS NOT NULL
            ORDER BY o.completed_at_utc DESC;
            """, new { tenantId = scope.TenantId, uploadId }, cancellationToken: ct));
    }

    public async Task<OpResult<TabularFile>> ReadFileAsync(TenantScope scope, UploadDetail upload, CancellationToken ct = default)
    {
        await using var stream = await files.OpenReadAsync(upload.BlobPath, ct);
        if (stream is null) return OpResult<TabularFile>.Fail("No encontramos el archivo de esta carga. Volvé a subirlo.");
        using var buffer = new MemoryStream();
        await stream.CopyToAsync(buffer, ct);
        buffer.Position = 0;
        return TabularReader.Read(buffer, upload.FileName);
    }

    public async Task<OpResult> ConfirmAsync(TenantScope scope, int uploadId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var changed = await session.Connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.upload_batch
            SET status_code = 'validating', status_changed_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId AND upload_id = @uploadId
              AND status_code = 'requires_confirmation' AND mapping_version_id IS NOT NULL;
            """, new { tenantId = scope.TenantId, uploadId }, cancellationToken: ct));

        if (changed == 1) return OpResult.Success;
        return await GetAsync(session.Connection, null, scope, uploadId, ct) is null
            ? OpResult.Fail(NotFoundMessage)
            : OpResult.Fail("Esta carga ya no se puede confirmar.");
    }

    public async Task<OpResult> CancelAsync(TenantScope scope, bool isAdmin, int uploadId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        var upload = await GetAsync(db, null, scope, uploadId, ct);
        if (upload is null) return OpResult.Fail(NotFoundMessage);
        if (!isAdmin && upload.UploadedByUserId != scope.UserAccountId)
            return OpResult.Fail("Solo quien subió la carga o un administrador la puede cancelar.");

        var changed = await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.upload_batch
            SET status_code = 'cancelled', status_changed_at_utc = SYSUTCDATETIME(), completed_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId AND upload_id = @uploadId
              AND (status_code = 'requires_mapping' OR status_code = 'requires_confirmation');
            """, new { tenantId = scope.TenantId, uploadId }, cancellationToken: ct));

        return changed == 1
            ? OpResult.Success
            : OpResult.Fail("Esta carga ya se está procesando o terminó: no se puede cancelar.");
    }
}
