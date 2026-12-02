using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using FLSolutions.Core.Tenancy;

namespace FLSolutions.Core.Config;

public sealed record UserPreferences(string SummaryFrequency, bool IsEmailEnabled);

public interface IPreferencesService
{
    Task<UserPreferences> GetAsync(TenantScope scope, CancellationToken ct = default);
    Task<OpResult> SaveAsync(TenantScope scope, string? summaryFrequency, bool isEmailEnabled, CancellationToken ct = default);
    Task<OpResult> SaveCurrenciesAsync(TenantScope scope, string? currency1, string? currency2, CancellationToken ct = default);
}

/// <summary>Preferencias de cada usuario (resumen por mail) y monedas de reporte del cliente.</summary>
public sealed class PreferencesService(IDbSessionFactory sessions) : IPreferencesService
{
    public static readonly IReadOnlyList<Option> Frequencies =
    [
        new("weekly", "Una vez por semana"),
        new("monthly", "Una vez por mes"),
        new("none", "No quiero recibirlo"),
    ];

    public async Task<UserPreferences> GetAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return await session.Connection.QuerySingleOrDefaultAsync<UserPreferences>(new CommandDefinition(
                   """
                   SELECT summary_frequency AS SummaryFrequency, is_email_enabled AS IsEmailEnabled
                   FROM ops.report_setting
                   WHERE user_account_id = @userId;
                   """, new { userId = scope.UserAccountId }, cancellationToken: ct))
               ?? new UserPreferences("weekly", true);
    }

    public async Task<OpResult> SaveAsync(TenantScope scope, string? summaryFrequency, bool isEmailEnabled, CancellationToken ct = default)
    {
        if (Frequencies.All(f => f.Code != summaryFrequency)) return OpResult.Fail("Elegí cada cuánto querés el resumen.");

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        await session.Connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.report_setting
            SET summary_frequency = @frequency, is_email_enabled = @enabled, updated_at_utc = SYSUTCDATETIME()
            WHERE user_account_id = @userId;
            IF @@ROWCOUNT = 0
                INSERT INTO ops.report_setting (tenant_id, user_account_id, summary_frequency, is_email_enabled)
                VALUES (@tenantId, @userId, @frequency, @enabled);
            """,
            new { tenantId = scope.TenantId, userId = scope.UserAccountId, frequency = summaryFrequency, enabled = isEmailEnabled && summaryFrequency != "none" },
            cancellationToken: ct));
        return OpResult.Success;
    }

    public async Task<OpResult> SaveCurrenciesAsync(TenantScope scope, string? currency1, string? currency2, CancellationToken ct = default)
    {
        if (!ConfigCatalog.IsCurrency(currency1) || !ConfigCatalog.IsCurrency(currency2)) return OpResult.Fail("Elegí las dos monedas de la lista.");
        if (currency1 == currency2) return OpResult.Fail("La Moneda 1 y la Moneda 2 tienen que ser distintas.");

        // El cambio queda auditado por el trigger de ops.tenant.
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        await session.Connection.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.tenant
            SET report_currency_1 = @currency1, report_currency_2 = @currency2, updated_at_utc = SYSUTCDATETIME()
            WHERE tenant_id = @tenantId;
            """, new { tenantId = scope.TenantId, currency1, currency2 }, cancellationToken: ct));
        return OpResult.Success;
    }
}
