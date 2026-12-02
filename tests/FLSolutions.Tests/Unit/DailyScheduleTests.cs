using FLSolutions.Core.Background;

namespace FLSolutions.Tests.Unit;

public class DailyScheduleTests
{
    private static readonly DateTime Morning = new(2026, 12, 1, 7, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void Corre_la_primera_vez_despues_de_la_hora()
        => Assert.True(DailySchedule.IsDue(null, Morning, runHourUtc: 6));

    [Fact]
    public void No_corre_antes_de_la_hora()
        => Assert.False(DailySchedule.IsDue(null, Morning.AddHours(-2), runHourUtc: 6));

    [Fact]
    public void No_corre_dos_veces_el_mismo_dia()
        => Assert.False(DailySchedule.IsDue(new DateOnly(2026, 12, 1), Morning.AddHours(10), runHourUtc: 6));

    [Fact]
    public void Vuelve_a_correr_al_dia_siguiente()
        => Assert.True(DailySchedule.IsDue(new DateOnly(2026, 12, 1), Morning.AddDays(1), runHourUtc: 6));
}
