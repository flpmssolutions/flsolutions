using Dapper;
using FLSolutions.Core.Data;
using FLSolutions.Core.Settings;
using FLSolutions.Core.Tenancy;

namespace FLSolutions.Core.Home;

public sealed record PropertyOption(int PropertyId, string Name);

public sealed record AiSummary(string Text, DateOnly PeriodStart, DateOnly PeriodEnd, DateTime GeneratedAtUtc);

public enum AlertSeverity { Info, Warning }

/// <summary>Aviso de calidad de datos del inicio: qué pasa y qué puede hacer el cliente.</summary>
public sealed record DataAlert(string Code, AlertSeverity Severity, string Title, string Detail);

public sealed record HomeData(
    IReadOnlyList<PropertyOption> Properties,
    int? SelectedPropertyId,
    HomeKpis Kpis,
    IReadOnlyList<DataAlert> Alerts,
    AiSummary? LastSummary,
    Uri? PowerBiUrl);

public interface IHomeService
{
    Task<HomeData> GetAsync(TenantScope scope, int? propertyId, CancellationToken ct = default);
}

public sealed class HomeService(IDbSessionFactory sessions, IPlatformSettingsService settingsService) : IHomeService
{
    public async Task<HomeData> GetAsync(TenantScope scope, int? propertyId, CancellationToken ct = default)
    {
        var settings = await settingsService.GetAsync(ct);
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;

        var properties = (await db.QueryAsync<PropertyOption>(new CommandDefinition(
            "SELECT property_id AS PropertyId, name AS Name FROM ops.property WHERE status_code = 'active' ORDER BY name;",
            cancellationToken: ct))).ToList();

        // Una propiedad que no es del cliente (o no existe) se ignora: se muestran todas.
        if (propertyId is not null && properties.All(p => p.PropertyId != propertyId))
            propertyId = null;

        var utcToday = DateOnly.FromDateTime(DateTime.UtcNow);
        var from = HomePeriods.For(utcToday.AddDays(1)).Earliest.AddDays(-1);

        var rows = await db.QueryAsync<KpiDayRow>(new CommandDefinition(
            """
            SELECT k.property_id AS PropertyId, k.kpi_date AS KpiDate,
                   CAST(SYSDATETIMEOFFSET() AT TIME ZONE p.time_zone AS DATE) AS PropertyToday,
                   k.nights_available AS NightsAvailable, k.nights_occupied AS NightsOccupied,
                   k.lodging_revenue AS LodgingRevenue, k.lodging_revenue_1 AS LodgingRevenue1,
                   k.reservations_created AS ReservationsCreated
            FROM bi.kpi_daily AS k
            INNER JOIN ops.property AS p ON p.tenant_id = k.tenant_id AND p.property_id = k.property_id
            WHERE p.status_code = 'active'
              AND k.kpi_date >= @from AND k.kpi_date <= @to
              AND (@propertyId IS NULL OR k.property_id = @propertyId);
            """,
            new { from = from.ToDateTime(TimeOnly.MinValue), to = utcToday.AddDays(1).ToDateTime(TimeOnly.MinValue), propertyId },
            cancellationToken: ct));

        var kpis = HomeKpis.Build(
            rows.Select(r => new KpiDay(
                r.PropertyId, DateOnly.FromDateTime(r.KpiDate), DateOnly.FromDateTime(r.PropertyToday),
                r.NightsAvailable, r.NightsOccupied, r.LodgingRevenue, r.LodgingRevenue1, r.ReservationsCreated)),
            ArgentinaToday());

        var alerts = await AlertQueries.GetAsync(db, settings, ct);

        var summaryRow = await db.QuerySingleOrDefaultAsync<AiSummaryRow>(new CommandDefinition(
            """
            SELECT TOP (1) summary_text AS SummaryText, period_start AS PeriodStart, period_end AS PeriodEnd,
                   generated_at_utc AS GeneratedAtUtc
            FROM ops.ai_summary
            WHERE numbers_validated = 1
            ORDER BY generated_at_utc DESC;
            """,
            cancellationToken: ct));
        var summary = summaryRow is null
            ? null
            : new AiSummary(summaryRow.SummaryText, DateOnly.FromDateTime(summaryRow.PeriodStart),
                DateOnly.FromDateTime(summaryRow.PeriodEnd), summaryRow.GeneratedAtUtc);

        return new HomeData(properties, propertyId, kpis, alerts, summary, settings.PowerBiUrl);
    }

    private static DateOnly ArgentinaToday()
        => DateOnly.FromDateTime(TimeZoneInfo.ConvertTimeBySystemTimeZoneId(DateTime.UtcNow, "Argentina Standard Time"));

    private sealed class KpiDayRow
    {
        public int PropertyId { get; set; }
        public DateTime KpiDate { get; set; }
        public DateTime PropertyToday { get; set; }
        public int NightsAvailable { get; set; }
        public int NightsOccupied { get; set; }
        public decimal LodgingRevenue { get; set; }
        public decimal? LodgingRevenue1 { get; set; }
        public int ReservationsCreated { get; set; }
    }

    private sealed class AiSummaryRow
    {
        public string SummaryText { get; set; } = "";
        public DateTime PeriodStart { get; set; }
        public DateTime PeriodEnd { get; set; }
        public DateTime GeneratedAtUtc { get; set; }
    }
}
