namespace FLSolutions.Core.Home;

/// <summary>Rango de fechas con ambos extremos incluidos. Vacío si <see cref="To"/> es anterior a <see cref="From"/>.</summary>
public readonly record struct DateRange(DateOnly From, DateOnly To)
{
    public bool IsEmpty => To < From;
    public bool Contains(DateOnly date) => date >= From && date <= To;
}

/// <summary>
/// Los cuatro períodos que compara el inicio:
/// el mes en curso hasta ayer contra los mismos días del mes anterior (ritmo),
/// y el último mes cerrado contra el mismo mes del año pasado (estacionalidad).
/// </summary>
public sealed record HomePeriods(
    DateRange MonthToDate,
    DateRange PreviousMonthSameDays,
    DateRange LastClosedMonth,
    DateRange SameMonthLastYear)
{
    public static HomePeriods For(DateOnly today)
    {
        var firstOfMonth = new DateOnly(today.Year, today.Month, 1);
        var firstOfPrevious = firstOfMonth.AddMonths(-1);
        var closedDays = today.Day - 1; // días ya cerrados del mes en curso; 0 el día 1

        var previousLength = DateTime.DaysInMonth(firstOfPrevious.Year, firstOfPrevious.Month);
        var previousTo = firstOfPrevious.AddDays(Math.Min(closedDays, previousLength) - 1);

        var firstLastYear = firstOfPrevious.AddYears(-1);
        return new HomePeriods(
            new DateRange(firstOfMonth, today.AddDays(-1)),
            new DateRange(firstOfPrevious, previousTo),
            new DateRange(firstOfPrevious, firstOfMonth.AddDays(-1)),
            new DateRange(firstLastYear, firstLastYear.AddMonths(1).AddDays(-1)));
    }

    /// <summary>Primer día que hace falta leer para armar los cuatro períodos.</summary>
    public DateOnly Earliest => SameMonthLastYear.From;
}

/// <summary>Un día de KPIs de una propiedad, con el ingreso ya convertido a la Moneda 1 del cliente.</summary>
public sealed record KpiDay(
    int PropertyId,
    DateOnly Date,
    DateOnly PropertyToday,
    int NightsAvailable,
    int NightsOccupied,
    decimal LodgingRevenue,
    decimal? LodgingRevenueInCurrency1,
    int ReservationsCreated);

/// <summary>Sumas de un período. Los ratios se calculan acá, nunca se promedian promedios.</summary>
public sealed record KpiTotals(int Days, int NightsAvailable, int NightsOccupied, decimal? Revenue, int ReservationsCreated)
{
    public static readonly KpiTotals Empty = new(0, 0, 0, 0m, 0);

    /// <summary>
    /// Hay algo para mostrar o comparar solo si hubo noches disponibles. Un período anterior al primer
    /// archivo del cliente puede tener filas (reservas hechas con anticipación) pero ninguna noche.
    /// </summary>
    public bool HasData => NightsAvailable > 0;
    public decimal? Occupancy => NightsAvailable > 0 ? (decimal)NightsOccupied / NightsAvailable : null;
    public decimal? Adr => NightsOccupied > 0 && Revenue is not null ? Revenue / NightsOccupied : null;
    public decimal? RevPar => NightsAvailable > 0 && Revenue is not null ? Revenue / NightsAvailable : null;
}

public sealed record KpiComparison(DateRange CurrentRange, KpiTotals Current, DateRange PreviousRange, KpiTotals Previous);

public sealed record HomeKpis(DateOnly Today, KpiComparison MonthToDate, KpiComparison LastClosedMonth)
{
    /// <summary>
    /// Arma las dos comparaciones. Cada propiedad usa su propio "hoy" (su zona horaria);
    /// <paramref name="fallbackToday"/> se usa para rotular cuando no hay datos.
    /// </summary>
    public static HomeKpis Build(IEnumerable<KpiDay> days, DateOnly fallbackToday)
    {
        var list = days as IReadOnlyCollection<KpiDay> ?? days.ToList();
        var today = list.Count > 0 ? list.Max(d => d.PropertyToday) : fallbackToday;
        var labels = HomePeriods.For(today);

        var mtd = new Accumulator();
        var mtdPrevious = new Accumulator();
        var closed = new Accumulator();
        var closedPrevious = new Accumulator();

        foreach (var group in list.GroupBy(d => (d.PropertyId, d.PropertyToday)))
        {
            var periods = HomePeriods.For(group.Key.PropertyToday);
            foreach (var day in group)
            {
                if (periods.MonthToDate.Contains(day.Date)) mtd.Add(day);
                if (periods.PreviousMonthSameDays.Contains(day.Date)) mtdPrevious.Add(day);
                if (periods.LastClosedMonth.Contains(day.Date)) closed.Add(day);
                if (periods.SameMonthLastYear.Contains(day.Date)) closedPrevious.Add(day);
            }
        }

        return new HomeKpis(
            today,
            new KpiComparison(labels.MonthToDate, mtd.ToTotals(), labels.PreviousMonthSameDays, mtdPrevious.ToTotals()),
            new KpiComparison(labels.LastClosedMonth, closed.ToTotals(), labels.SameMonthLastYear, closedPrevious.ToTotals()));
    }

    private sealed class Accumulator
    {
        private int _days, _available, _occupied, _reservations;
        private decimal _revenue;
        private bool _revenueUnknown;

        public void Add(KpiDay day)
        {
            _days++;
            _available += day.NightsAvailable;
            _occupied += day.NightsOccupied;
            _reservations += day.ReservationsCreated;

            // Un monto sin cotización no se puede sumar: mejor no mostrar el ingreso que mostrar uno incompleto.
            if (day.LodgingRevenueInCurrency1 is { } converted)
                _revenue += converted;
            else if (day.LodgingRevenue != 0)
                _revenueUnknown = true;
        }

        public KpiTotals ToTotals()
            => new(_days, _available, _occupied, _revenueUnknown ? null : _revenue, _reservations);
    }
}
