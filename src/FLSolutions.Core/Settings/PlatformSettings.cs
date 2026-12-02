using System.Globalization;
using Dapper;
using FLSolutions.Core.Data;

namespace FLSolutions.Core.Settings;

/// <summary>Ajustes globales de <c>ops.platform_setting</c> (umbrales de alertas, URL del tablero).</summary>
public sealed class PlatformSettings(IReadOnlyDictionary<string, string> values)
{
    public const string PowerBiReportUrl = "powerbi_report_url";
    public const string AlertDaysWithoutUpload = "alert_days_without_upload";
    public const string AlertEstimatedNightsPct = "alert_estimated_nights_pct";
    public const string AlertUnitIdleDays = "alert_unit_idle_days";

    public string? GetString(string key)
        => values.TryGetValue(key, out var value) && !string.IsNullOrWhiteSpace(value) ? value.Trim() : null;

    public int GetInt(string key, int fallback)
        => values.TryGetValue(key, out var value)
           && int.TryParse(value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var number)
            ? number
            : fallback;

    /// <summary>URL del tablero, solo si es una dirección https válida.</summary>
    public Uri? PowerBiUrl
        => Uri.TryCreate(GetString(PowerBiReportUrl), UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps
            ? uri
            : null;
}

public interface IPlatformSettingsService
{
    Task<PlatformSettings> GetAsync(CancellationToken ct = default);
}

public sealed class PlatformSettingsService(IDbSessionFactory sessions) : IPlatformSettingsService
{
    public async Task<PlatformSettings> GetAsync(CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        var rows = await session.Connection.QueryAsync<(string Key, string Value)>(new CommandDefinition(
            "SELECT setting_key, setting_value FROM ops.platform_setting;", cancellationToken: ct));
        return new PlatformSettings(rows.ToDictionary(r => r.Key, r => r.Value, StringComparer.OrdinalIgnoreCase));
    }
}
