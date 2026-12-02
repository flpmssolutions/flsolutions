using Dapper;
using FLSolutions.Core.Settings;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Home;

/// <summary>
/// Las cinco alertas de calidad de datos del inicio. Todas salen de tablas del cliente (la conexión ya
/// tiene su tenant en la sesión) y cada una dice qué hacer. Los umbrales están en <c>ops.platform_setting</c>.
/// </summary>
internal static class AlertQueries
{
    public static async Task<IReadOnlyList<DataAlert>> GetAsync(SqlConnection db, PlatformSettings settings, CancellationToken ct)
    {
        var alerts = new List<DataAlert>();
        var maxDaysWithoutUpload = settings.GetInt(PlatformSettings.AlertDaysWithoutUpload, 7);
        var maxEstimatedPct = settings.GetInt(PlatformSettings.AlertEstimatedNightsPct, 30);
        var idleDays = settings.GetInt(PlatformSettings.AlertUnitIdleDays, 60);

        var last = await db.QuerySingleOrDefaultAsync<LastUpload>(new CommandDefinition(
            """
            SELECT TOP (1) b.upload_id AS UploadId, b.status_code AS StatusCode, b.file_name AS FileName,
                   ISNULL(b.rows_rejected, 0) AS RowsRejected,
                   DATEDIFF(DAY, b.created_at_utc, SYSUTCDATETIME()) AS DaysAgo
            FROM ops.upload_batch AS b
            WHERE b.status_code <> 'cancelled'
            ORDER BY b.created_at_utc DESC, b.upload_id DESC;
            """,
            cancellationToken: ct));

        // 1. La última carga terminó con observaciones o falló.
        if (last?.StatusCode == "failed")
        {
            alerts.Add(new DataAlert("last_upload_failed", AlertSeverity.Warning,
                "Tu última carga falló",
                $"El archivo «{last.FileName}» no se pudo importar y no cambió ningún dato. Revisá el detalle de la carga y volvé a subirlo."));
        }
        else if (last?.StatusCode == "completed_with_warnings")
        {
            alerts.Add(new DataAlert("last_upload_warnings", AlertSeverity.Warning,
                "Tu última carga tiene filas sin importar",
                $"{Plural(last.RowsRejected, "fila quedó", "filas quedaron")} afuera de «{last.FileName}». Corregilas en tu planilla y subila de nuevo: las reservas ya cargadas no se duplican."));
        }

        // 2. Hace mucho que no se carga nada.
        if (last is null)
        {
            alerts.Add(new DataAlert("no_uploads", AlertSeverity.Info,
                "Todavía no subiste ningún archivo",
                "Subí tu primera exportación de reservas para empezar a ver tus indicadores."));
        }
        else if (last.DaysAgo > maxDaysWithoutUpload)
        {
            alerts.Add(new DataAlert("stale_data", AlertSeverity.Warning,
                $"Pasaron {last.DaysAgo} días desde tu última carga",
                "Los indicadores pueden estar desactualizados. Subí una exportación reciente de tus reservas."));
        }

        // 3. Muchas noches del mes con montos estimados (la fuente trae solo el total de la reserva).
        var estimated = await db.QuerySingleAsync<(int Total, int Estimated)>(new CommandDefinition(
            """
            SELECT COUNT(*), ISNULL(SUM(CASE WHEN n.is_estimated = 1 THEN 1 ELSE 0 END), 0)
            FROM analytics.reservation_night AS n
            INNER JOIN ops.property AS p ON p.tenant_id = n.tenant_id AND p.property_id = n.property_id
            CROSS APPLY (SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.time_zone AS DATE) AS today) AS d
            WHERE n.stay_date >= DATEFROMPARTS(YEAR(d.today), MONTH(d.today), 1)
              AND n.stay_date < DATEADD(MONTH, 1, DATEFROMPARTS(YEAR(d.today), MONTH(d.today), 1));
            """,
            cancellationToken: ct));
        if (estimated.Total > 0)
        {
            var pct = 100m * estimated.Estimated / estimated.Total;
            if (pct > maxEstimatedPct)
            {
                alerts.Add(new DataAlert("estimated_amounts", AlertSeverity.Info,
                    $"El {pct:0} % de las noches de este mes tiene montos estimados",
                    "Tu archivo trae solo el total de cada reserva, así que lo repartimos en partes iguales entre las noches. Si tu fuente puede exportar el precio por noche, el ADR diario va a ser más preciso."));
            }
        }

        // 4. Unidades activas que no tienen ninguna noche reservada hace rato.
        var idleUnits = (await db.QueryAsync<string>(new CommandDefinition(
            """
            SELECT u.name
            FROM ops.unit AS u
            INNER JOIN ops.property AS p ON p.tenant_id = u.tenant_id AND p.property_id = u.property_id
            CROSS APPLY (SELECT CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.time_zone AS DATE) AS today) AS d
            WHERE u.status_code = 'active' AND p.status_code = 'active'
              AND u.created_at_utc < DATEADD(DAY, -@idleDays, SYSUTCDATETIME())
              AND NOT EXISTS (
                    SELECT 1
                    FROM analytics.reservation_night AS n
                    WHERE n.tenant_id = u.tenant_id AND n.unit_id = u.unit_id
                      AND n.stay_date >= DATEADD(DAY, -@idleDays, d.today))
            ORDER BY u.name;
            """,
            new { idleDays }, cancellationToken: ct))).ToList();
        if (idleUnits.Count > 0)
        {
            alerts.Add(new DataAlert("idle_units", AlertSeverity.Info,
                $"{Plural(idleUnits.Count, "unidad no tiene", "unidades no tienen")} reservas hace más de {idleDays} días",
                $"{string.Join(", ", idleUnits.Take(5))}{(idleUnits.Count > 5 ? " y otras" : "")}. Si ya no se alquila, desactivala para que no baje la ocupación; si se alquila, puede que falte vincular su anuncio."));
        }

        // 5. Anuncios del archivo que no corresponden a ninguna unidad.
        if (last is not null)
        {
            var unlinked = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                """
                SELECT COUNT(DISTINCT ISNULL(s.source_unit_ref, CONCAT(N'fila ', e.source_row_number)))
                FROM ops.upload_row_error AS e
                LEFT JOIN staging.reservation AS s
                    ON s.tenant_id = e.tenant_id AND s.upload_id = e.upload_id AND s.source_row_number = e.source_row_number
                WHERE e.upload_id = @uploadId AND e.error_code = 'unknown_unit';
                """,
                new { uploadId = last.UploadId }, cancellationToken: ct));
            if (unlinked > 0)
            {
                alerts.Add(new DataAlert("unlinked_listings", AlertSeverity.Warning,
                    $"{Plural(unlinked, "anuncio", "anuncios")} sin vincular a una unidad",
                    "Las reservas de esos anuncios no se importaron. Indicá a qué unidad corresponde cada uno y volvé a subir el archivo."));
            }
        }

        return alerts;
    }

    private static string Plural(int count, string singular, string plural)
        => count == 1 ? $"1 {singular}" : $"{count} {plural}";

    private sealed class LastUpload
    {
        public int UploadId { get; set; }
        public string StatusCode { get; set; } = "";
        public string FileName { get; set; } = "";
        public int RowsRejected { get; set; }
        public int DaysAgo { get; set; }
    }
}
