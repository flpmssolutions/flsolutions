using Dapper;
using FLSolutions.Core.Data;
using FLSolutions.Core.Files;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;

namespace FLSolutions.Core.Background;

public sealed class BackgroundWorkOptions
{
    public const string SectionName = "BackgroundWork";

    /// <summary>Encendido solo donde el portal hace también de proceso en segundo plano (dev). En prod lo corre un job aparte.</summary>
    public bool Enabled { get; set; }

    public int PollSeconds { get; set; } = 5;

    /// <summary>Hora UTC desde la que corre la pasada diaria (6 UTC = 3 de Argentina).</summary>
    public int DailyRunUtcHour { get; set; } = 6;
}

/// <summary>Pide la actualización del tablero de Power BI de un cliente cuando hay datos nuevos.</summary>
public interface IPowerBiRefresher
{
    Task RequestRefreshAsync(int tenantId, CancellationToken ct = default);
}

/// <summary>Versión de dev: no hay Power BI conectado; el pedido solo queda en el log.</summary>
public sealed class LogPowerBiRefresher(ILogger<LogPowerBiRefresher> logger) : IPowerBiRefresher
{
    public Task RequestRefreshAsync(int tenantId, CancellationToken ct = default)
    {
        logger.LogInformation("Pedido de actualización del tablero para el cliente {TenantId} (en dev no se llama a Power BI).", tenantId);
        return Task.CompletedTask;
    }
}

/// <summary>Cuándo toca la pasada diaria.</summary>
public static class DailySchedule
{
    public static bool IsDue(DateOnly? lastRunUtcDate, DateTime utcNow, int runHourUtc)
        => utcNow.Hour >= runHourUtc && lastRunUtcDate != DateOnly.FromDateTime(utcNow);
}

public sealed record WorkSummary(int Uploads, int RecalcRequests, int Failures);

public interface IBackgroundWorkRunner
{
    /// <summary>Atiende las cargas confirmadas y los pedidos de recálculo de cada cliente con trabajo pendiente.</summary>
    Task<WorkSummary> RunPendingWorkAsync(CancellationToken ct = default);

    /// <summary>Corre la pasada diaria de cada cliente activo si todavía no corrió hoy. Devuelve si corrió.</summary>
    Task<bool> RunDailyIfDueAsync(DateTime utcNow, CancellationToken ct = default);
}

/// <summary>
/// El proceso en segundo plano (D7): un cliente por vez, con la identidad del job y el tenant fijado en la sesión.
/// Un error en una carga o en un pedido se registra y no frena al resto.
/// </summary>
public sealed class BackgroundWorkRunner(
    IDbSessionFactory sessions,
    IFileStore files,
    IPowerBiRefresher powerBi,
    IOptions<BackgroundWorkOptions> options,
    ILogger<BackgroundWorkRunner> logger) : IBackgroundWorkRunner
{
    private const int ProcedureTimeoutSeconds = 600;
    private DateOnly? _lastDailyRun;

    public async Task<WorkSummary> RunPendingWorkAsync(CancellationToken ct = default)
    {
        List<int> tenants;
        await using (var list = await sessions.OpenAsync(DbRole.Job, null, null, ct))
            tenants = (await list.Connection.QueryAsync<int>(new CommandDefinition(
                "EXEC ops.usp_list_pending_work;", cancellationToken: ct))).ToList();

        int uploads = 0, recalcs = 0, failures = 0;
        foreach (var tenantId in tenants)
        {
            ct.ThrowIfCancellationRequested();
            try
            {
                var result = await RunTenantAsync(tenantId, ct);
                uploads += result.Uploads;
                recalcs += result.RecalcRequests;
                failures += result.Failures;
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                failures++;
                logger.LogError(ex, "Falló el trabajo pendiente del cliente {TenantId}.", tenantId);
            }
        }

        return new WorkSummary(uploads, recalcs, failures);
    }

    private async Task<WorkSummary> RunTenantAsync(int tenantId, CancellationToken ct)
    {
        await using var session = await sessions.OpenJobAsync(tenantId, ct);
        var db = session.Connection;
        if (!await TryLockTenantAsync(db, tenantId, ct))
        {
            logger.LogInformation("El cliente {TenantId} ya lo está atendiendo otro proceso.", tenantId);
            return new WorkSummary(0, 0, 0);
        }

        int uploads = 0, recalcs = 0, failures = 0;
        var refreshDashboard = false;

        var pending = (await db.QueryAsync<(int UploadId, string StatusCode)>(new CommandDefinition(
            """
            SELECT upload_id, status_code FROM ops.upload_batch
            WHERE tenant_id = @tenantId AND (status_code = 'validating' OR status_code = 'ready_to_import')
            ORDER BY created_at_utc, upload_id;
            """, new { tenantId }, cancellationToken: ct))).ToList();

        foreach (var (uploadId, status) in pending)
        {
            uploads++;
            try
            {
                if (await ProcessUploadAsync(db, tenantId, uploadId, status, ct)) refreshDashboard = true;
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                failures++;
                logger.LogError(ex, "Falló la carga {UploadId} del cliente {TenantId}.", uploadId, tenantId);
                await MarkFailedAsync(db, tenantId, uploadId, "processing_error", ct);
            }
        }

        var requests = (await db.QueryAsync<int>(new CommandDefinition(
            """
            SELECT recalc_request_id FROM ops.recalc_request
            WHERE tenant_id = @tenantId AND status_code = 'pending'
            ORDER BY requested_at_utc, recalc_request_id;
            """, new { tenantId }, cancellationToken: ct))).ToList();

        foreach (var requestId in requests)
        {
            recalcs++;
            try
            {
                await db.ExecuteAsync(new CommandDefinition(
                    "EXEC analytics.usp_recalc_request_process @recalc_request_id = @requestId;",
                    new { requestId }, commandTimeout: ProcedureTimeoutSeconds, cancellationToken: ct));
            }
            catch (SqlException ex)
            {
                // El procedimiento ya dejó el pedido fallido con el motivo; no se reintenta solo.
                failures++;
                logger.LogError(ex, "Falló el pedido de recálculo {RequestId} del cliente {TenantId}.", requestId, tenantId);
            }
        }

        if (refreshDashboard) await powerBi.RequestRefreshAsync(tenantId, ct);
        return new WorkSummary(uploads, recalcs, failures);
    }

    /// <summary>Lee el archivo (si hace falta), valida e importa. Devuelve si quedaron reservas nuevas o cambiadas.</summary>
    private async Task<bool> ProcessUploadAsync(SqlConnection db, int tenantId, int uploadId, string status, CancellationToken ct)
    {
        if (status == "validating")
        {
            var failure = await StagingWriter.WriteAsync(db, files, tenantId, uploadId, ct);
            if (failure is not null)
            {
                logger.LogWarning("La carga {UploadId} del cliente {TenantId} no se pudo leer: {Reason}", uploadId, tenantId, failure.LogMessage);
                await MarkFailedAsync(db, tenantId, uploadId, failure.ErrorCode, ct);
                return false;
            }

            await db.ExecuteAsync(new CommandDefinition(
                "EXEC analytics.usp_upload_validate @upload_id = @uploadId;",
                new { uploadId }, commandTimeout: ProcedureTimeoutSeconds, cancellationToken: ct));
        }

        if (await StatusAsync(db, tenantId, uploadId, ct) == "ready_to_import")
            await db.ExecuteAsync(new CommandDefinition(
                "EXEC analytics.usp_upload_import @upload_id = @uploadId;",
                new { uploadId }, commandTimeout: ProcedureTimeoutSeconds, cancellationToken: ct));

        var final = await db.QuerySingleAsync<(string StatusCode, int? RowsAccepted)>(new CommandDefinition(
            "SELECT status_code, rows_accepted FROM ops.upload_batch WHERE tenant_id = @tenantId AND upload_id = @uploadId;",
            new { tenantId, uploadId }, cancellationToken: ct));
        logger.LogInformation("Carga {UploadId} del cliente {TenantId}: {Status}.", uploadId, tenantId, final.StatusCode);
        return final.StatusCode is "completed" or "completed_with_warnings" && final.RowsAccepted > 0;
    }

    private static Task<string?> StatusAsync(SqlConnection db, int tenantId, int uploadId, CancellationToken ct)
        => db.QuerySingleOrDefaultAsync<string?>(new CommandDefinition(
            "SELECT status_code FROM ops.upload_batch WHERE tenant_id = @tenantId AND upload_id = @uploadId;",
            new { tenantId, uploadId }, cancellationToken: ct));

    /// <summary>Deja la carga fallida con un código del catálogo, salvo que ya haya terminado.</summary>
    private static Task MarkFailedAsync(SqlConnection db, int tenantId, int uploadId, string errorCode, CancellationToken ct)
        => db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.upload_batch
            SET status_code = 'failed', error_code = @errorCode, status_changed_at_utc = SYSUTCDATETIME(), completed_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId AND upload_id = @uploadId
              AND status_code <> 'completed' AND status_code <> 'completed_with_warnings'
              AND status_code <> 'failed' AND status_code <> 'cancelled';
            """, new { tenantId, uploadId, errorCode }, cancellationToken: ct));

    /// <summary>Un solo proceso por cliente a la vez. El bloqueo es de la sesión: se suelta al cerrar la conexión.</summary>
    private static async Task<bool> TryLockTenantAsync(SqlConnection db, int tenantId, CancellationToken ct)
    {
        var result = await db.ExecuteScalarAsync<int>(new CommandDefinition(
            """
            DECLARE @result INT;
            EXEC @result = sys.sp_getapplock @Resource = @resource, @LockMode = 'Exclusive', @LockOwner = 'Session', @LockTimeout = 0;
            SELECT @result;
            """, new { resource = $"fls-tenant-{tenantId}" }, cancellationToken: ct));
        return result >= 0;
    }

    public async Task<bool> RunDailyIfDueAsync(DateTime utcNow, CancellationToken ct = default)
    {
        if (!DailySchedule.IsDue(_lastDailyRun, utcNow, options.Value.DailyRunUtcHour)) return false;

        List<int> tenants;
        await using (var list = await sessions.OpenAsync(DbRole.Job, null, null, ct))
            tenants = (await list.Connection.QueryAsync<int>(new CommandDefinition(
                "EXEC ops.usp_list_active_tenants;", cancellationToken: ct))).ToList();

        foreach (var tenantId in tenants)
        {
            ct.ThrowIfCancellationRequested();
            try
            {
                await using var session = await sessions.OpenJobAsync(tenantId, ct);
                if (!await TryLockTenantAsync(session.Connection, tenantId, ct)) continue;
                await session.Connection.ExecuteAsync(new CommandDefinition(
                    "EXEC analytics.usp_tenant_daily_refresh;", commandTimeout: ProcedureTimeoutSeconds, cancellationToken: ct));
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                logger.LogError(ex, "Falló la pasada diaria del cliente {TenantId}.", tenantId);
            }
        }

        _lastDailyRun = DateOnly.FromDateTime(utcNow);
        logger.LogInformation("Pasada diaria terminada para {Count} clientes.", tenants.Count);
        return true;
    }
}

/// <summary>Corre el proceso en segundo plano dentro del portal (solo donde <c>BackgroundWork:Enabled</c> está encendido).</summary>
public sealed class BackgroundWorkService(
    IBackgroundWorkRunner runner,
    IOptions<BackgroundWorkOptions> options,
    ILogger<BackgroundWorkService> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        if (!options.Value.Enabled)
        {
            logger.LogInformation("Proceso en segundo plano apagado en este ambiente (BackgroundWork:Enabled).");
            return;
        }

        logger.LogInformation("Proceso en segundo plano encendido: revisa el trabajo pendiente cada {Seconds} s.", options.Value.PollSeconds);
        var delay = TimeSpan.FromSeconds(Math.Max(1, options.Value.PollSeconds));

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await runner.RunPendingWorkAsync(stoppingToken);
                await runner.RunDailyIfDueAsync(DateTime.UtcNow, stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                logger.LogError(ex, "Falló una pasada del proceso en segundo plano.");
            }

            try { await Task.Delay(delay, stoppingToken); }
            catch (OperationCanceledException) { break; }
        }
    }
}
