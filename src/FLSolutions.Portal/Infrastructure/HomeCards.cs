using System.Globalization;
using FLSolutions.Core.Home;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>Una tarjeta de número del inicio. <see cref="Direction"/>: 1 sube, -1 baja, 0 igual o sin comparación.</summary>
public sealed record KpiCard(string Label, string Value, string? Delta, int Direction, string Previous, string GlossaryId);

public sealed record KpiSection(string Title, string Comparison, IReadOnlyList<KpiCard> Cards, bool HasData);

/// <summary>Convierte las sumas de un período en tarjetas con formato es-AR. Sin gráficos: eso es de Power BI.</summary>
public static class HomeCards
{
    private static readonly CultureInfo Culture = CultureInfo.GetCultureInfo("es-AR");

    public static KpiSection Build(string title, KpiComparison comparison, string currency)
    {
        var current = comparison.Current;
        // Sin noches disponibles en el período anterior no hay contra qué comparar ningún indicador.
        var previous = comparison.Previous.HasData ? comparison.Previous : null;

        var cards = new List<KpiCard>
        {
            Card("Ocupación", "ocupacion", current.Occupancy, previous?.Occupancy, Percent, asPoints: true),
            Card("ADR", "adr", current.Adr, previous?.Adr, v => Money(v, currency)),
            Card("RevPAR", "revpar", current.RevPar, previous?.RevPar, v => Money(v, currency)),
            Card("Ingresos por alojamiento", "ingresos", current.Revenue, previous?.Revenue, v => Money(v, currency)),
            Card("Reservas nuevas", "reservas", current.ReservationsCreated, previous?.ReservationsCreated,
                v => v.ToString("N0", Culture)),
        };

        var versus = previous is not null
            ? $"Comparado con {RangeLabel(comparison.PreviousRange)}"
            : $"Sin datos de {RangeLabel(comparison.PreviousRange)} para comparar";

        return new KpiSection($"{title}: {RangeLabel(comparison.CurrentRange)}", versus, cards, current.HasData);
    }

    private static KpiCard Card(string label, string glossaryId, decimal? current, decimal? previous,
        Func<decimal, string> format, bool asPoints = false)
    {
        var value = current is null ? "—" : format(current.Value);
        var previousText = previous is null ? "Sin dato anterior" : $"Antes: {format(previous.Value)}";

        if (current is null || previous is null)
            return new KpiCard(label, value, null, 0, previousText, glossaryId);

        string? delta;
        decimal change;
        if (asPoints)
        {
            change = (current.Value - previous.Value) * 100m;
            delta = $"{Signed(change, "0.0")} p.p.";
        }
        else if (previous.Value == 0)
        {
            return new KpiCard(label, value, null, 0, previousText, glossaryId);
        }
        else
        {
            change = (current.Value - previous.Value) / Math.Abs(previous.Value) * 100m;
            delta = $"{Signed(change, "0.0")} %";
        }

        var rounded = Math.Round(change, 1);
        return new KpiCard(label, value, delta, Math.Sign(rounded), previousText, glossaryId);
    }

    private static string Signed(decimal value, string format)
    {
        var rounded = Math.Round(value, 1);
        var sign = rounded > 0 ? "+" : rounded < 0 ? "−" : "";
        return sign + Math.Abs(rounded).ToString(format, Culture);
    }

    public static string Percent(decimal ratio) => (ratio * 100m).ToString("0.0", Culture) + " %";

    public static string Money(decimal amount, string currency) => $"{currency} {amount.ToString("N0", Culture)}";

    /// <summary>"1 al 13 de noviembre", "octubre de 2026" (mes completo) o "1 de noviembre" (un solo día).</summary>
    public static string RangeLabel(DateRange range)
    {
        if (range.IsEmpty)
            return Culture.DateTimeFormat.GetMonthName(range.From.Month) + " de " + range.From.Year.ToString(Culture);

        var month = Culture.DateTimeFormat.GetMonthName(range.From.Month);
        var isFullMonth = range.From.Day == 1
                          && range.From.Month == range.To.Month && range.From.Year == range.To.Year
                          && range.To.Day == DateTime.DaysInMonth(range.To.Year, range.To.Month);
        if (isFullMonth)
            return $"{month} de {range.From.Year.ToString(Culture)}";
        if (range.From == range.To)
            return $"{range.From.Day} de {month}";
        return $"{range.From.Day} al {range.To.Day} de {month}";
    }
}
