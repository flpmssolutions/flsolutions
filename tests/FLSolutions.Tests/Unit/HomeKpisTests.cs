using FLSolutions.Core.Data;
using FLSolutions.Core.Home;
using FLSolutions.Portal.Infrastructure;

namespace FLSolutions.Tests.Unit;

public class HomePeriodsTests
{
    private static DateOnly D(int y, int m, int d) => new(y, m, d);

    [Fact]
    public void A_mitad_de_mes_compara_hasta_ayer_contra_los_mismos_dias_del_mes_anterior()
    {
        var p = HomePeriods.For(D(2026, 11, 14));

        Assert.Equal(new DateRange(D(2026, 11, 1), D(2026, 11, 13)), p.MonthToDate);
        Assert.Equal(new DateRange(D(2026, 10, 1), D(2026, 10, 13)), p.PreviousMonthSameDays);
        Assert.Equal(new DateRange(D(2026, 10, 1), D(2026, 10, 31)), p.LastClosedMonth);
        Assert.Equal(new DateRange(D(2025, 10, 1), D(2025, 10, 31)), p.SameMonthLastYear);
    }

    [Fact]
    public void El_dia_1_el_mes_en_curso_todavia_no_tiene_dias_cerrados()
    {
        var p = HomePeriods.For(D(2026, 11, 1));

        Assert.True(p.MonthToDate.IsEmpty);
        Assert.True(p.PreviousMonthSameDays.IsEmpty);
        Assert.Equal(new DateRange(D(2026, 10, 1), D(2026, 10, 31)), p.LastClosedMonth);
    }

    [Fact]
    public void Si_el_mes_anterior_es_mas_corto_no_se_pasa_de_su_ultimo_dia()
    {
        var p = HomePeriods.For(D(2026, 3, 31));

        Assert.Equal(new DateRange(D(2026, 3, 1), D(2026, 3, 30)), p.MonthToDate);
        Assert.Equal(new DateRange(D(2026, 2, 1), D(2026, 2, 28)), p.PreviousMonthSameDays);
    }

    [Fact]
    public void En_enero_el_mes_cerrado_es_diciembre_del_ano_anterior()
    {
        var p = HomePeriods.For(D(2027, 1, 10));

        Assert.Equal(new DateRange(D(2026, 12, 1), D(2026, 12, 31)), p.LastClosedMonth);
        Assert.Equal(new DateRange(D(2025, 12, 1), D(2025, 12, 31)), p.SameMonthLastYear);
        Assert.Equal(D(2025, 12, 1), p.Earliest);
    }
}

public class HomeKpisTests
{
    private static readonly DateOnly Today = new(2026, 11, 14);

    private static KpiDay Day(DateOnly date, int available, int occupied, decimal revenue, decimal? converted, int reservations = 0, int property = 1, DateOnly? today = null)
        => new(property, date, today ?? Today, available, occupied, revenue, converted, reservations);

    [Fact]
    public void Los_ratios_salen_de_las_sumas_y_no_de_promediar_dias()
    {
        var kpis = HomeKpis.Build(
        [
            Day(new(2026, 11, 1), available: 3, occupied: 3, revenue: 300, converted: 300, reservations: 2),
            Day(new(2026, 11, 2), available: 3, occupied: 0, revenue: 0, converted: 0),
            Day(new(2026, 11, 14), available: 3, occupied: 3, revenue: 900, converted: 900), // hoy: no entra
        ], Today);

        var current = kpis.MonthToDate.Current;
        Assert.Equal(6, current.NightsAvailable);
        Assert.Equal(3, current.NightsOccupied);
        Assert.Equal(0.5m, current.Occupancy);
        Assert.Equal(100m, current.Adr);
        Assert.Equal(50m, current.RevPar);
        Assert.Equal(2, current.ReservationsCreated);
    }

    [Fact]
    public void Un_monto_sin_cotizacion_deja_el_ingreso_sin_dato_en_lugar_de_sumar_de_menos()
    {
        var kpis = HomeKpis.Build(
        [
            Day(new(2026, 11, 1), 3, 3, revenue: 300, converted: 300),
            Day(new(2026, 11, 2), 3, 3, revenue: 300, converted: null),
        ], Today);

        var current = kpis.MonthToDate.Current;
        Assert.Null(current.Revenue);
        Assert.Null(current.Adr);
        Assert.Null(current.RevPar);
        Assert.Equal(1m, current.Occupancy);
    }

    [Fact]
    public void Cada_propiedad_usa_su_propio_hoy()
    {
        // La propiedad 2 ya está en el día 15: su día 14 es un día cerrado.
        var kpis = HomeKpis.Build(
        [
            Day(new(2026, 11, 14), 1, 1, 100, 100, property: 1, today: new(2026, 11, 14)),
            Day(new(2026, 11, 14), 1, 1, 100, 100, property: 2, today: new(2026, 11, 15)),
        ], Today);

        Assert.Equal(1, kpis.MonthToDate.Current.NightsOccupied);
        Assert.Equal(new DateOnly(2026, 11, 15), kpis.Today);
    }

    [Fact]
    public void Sin_filas_no_hay_datos_y_los_ratios_quedan_vacios()
    {
        var kpis = HomeKpis.Build([], Today);

        Assert.False(kpis.MonthToDate.Current.HasData);
        Assert.Null(kpis.MonthToDate.Current.Occupancy);
        Assert.Equal(new DateRange(new(2026, 10, 1), new(2026, 10, 31)), kpis.LastClosedMonth.CurrentRange);
    }
}

public class HomeCardsTests
{
    private static KpiComparison Comparison(KpiTotals current, KpiTotals previous)
        => new(new DateRange(new(2026, 11, 1), new(2026, 11, 13)), current, new DateRange(new(2026, 10, 1), new(2026, 10, 13)), previous);

    [Fact]
    public void La_ocupacion_se_compara_en_puntos_y_los_montos_en_porcentaje()
    {
        var section = HomeCards.Build("Mes en curso",
            Comparison(new KpiTotals(13, 100, 70, 7_000_000m, 12), new KpiTotals(13, 100, 60, 5_000_000m, 10)), "ARS");

        var occupancy = section.Cards.Single(c => c.GlossaryId == "ocupacion");
        Assert.Equal("70,0 %", occupancy.Value);
        Assert.Equal("+10,0 p.p.", occupancy.Delta);
        Assert.Equal(1, occupancy.Direction);

        var revenue = section.Cards.Single(c => c.GlossaryId == "ingresos");
        Assert.Equal("ARS 7.000.000", revenue.Value);
        Assert.Equal("+40,0 %", revenue.Delta);

        Assert.Equal("Mes en curso: 1 al 13 de noviembre", section.Title);
        Assert.Equal("Comparado con 1 al 13 de octubre", section.Comparison);
    }

    [Fact]
    public void Una_baja_se_marca_hacia_abajo_y_sin_dato_anterior_no_hay_variacion()
    {
        var section = HomeCards.Build("Mes en curso",
            Comparison(new KpiTotals(13, 100, 50, 1000m, 5), KpiTotals.Empty), "USD");
        Assert.All(section.Cards, c => Assert.Null(c.Delta));
        Assert.StartsWith("Sin datos de", section.Comparison);

        var down = HomeCards.Build("Mes en curso",
            Comparison(new KpiTotals(13, 100, 50, 1000m, 5), new KpiTotals(13, 100, 60, 2000m, 10)), "USD");
        var adr = down.Cards.Single(c => c.GlossaryId == "adr");
        Assert.Equal(-1, adr.Direction);
        Assert.StartsWith("−", adr.Delta);
    }

    [Fact]
    public void Un_mes_completo_se_rotula_con_su_nombre()
        => Assert.Equal("octubre de 2026", HomeCards.RangeLabel(new DateRange(new(2026, 10, 1), new(2026, 10, 31))));
}

public class DatabaseOptionsTests
{
    [Theory]
    [InlineData("dev_portal'; DROP TABLE x; --")]
    [InlineData("dev portal")]
    [InlineData("[dbo]")]
    public void Un_nombre_de_usuario_raro_se_rechaza_antes_de_llegar_al_SQL(string name)
    {
        var options = new DbIdentityOptions { ConnectionString = "Server=x", ExecuteAsUser = name };
        Assert.Throws<InvalidOperationException>(() => options.Validate(DbRole.Portal));
    }

    [Fact]
    public void Sin_cadena_de_conexion_falla_con_un_mensaje_claro()
    {
        var error = Assert.Throws<InvalidOperationException>(() => new DbIdentityOptions().Validate(DbRole.Job));
        Assert.Contains("Database:Job:ConnectionString", error.Message);
    }
}
