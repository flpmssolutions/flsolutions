using System.Globalization;

namespace FLSolutions.Portal.Infrastructure;

/// <summary>Formatos de fecha y número para mostrar en el portal (es-AR, hora de Argentina).</summary>
public static class Display
{
    private static readonly TimeZoneInfo Argentina = FindArgentina();

    private static TimeZoneInfo FindArgentina()
    {
        try { return TimeZoneInfo.FindSystemTimeZoneById("Argentina Standard Time"); }
        catch (TimeZoneNotFoundException) { return TimeZoneInfo.FindSystemTimeZoneById("America/Argentina/Buenos_Aires"); }
    }

    public static string DateTime(DateTime utc)
        => TimeZoneInfo.ConvertTimeFromUtc(System.DateTime.SpecifyKind(utc, DateTimeKind.Utc), Argentina)
            .ToString("dd/MM/yyyy HH:mm", CultureInfo.GetCultureInfo("es-AR"));

    public static string Date(DateOnly? date) => date?.ToString("dd/MM/yyyy", CultureInfo.GetCultureInfo("es-AR")) ?? "—";

    public static string Amount(decimal? amount) => amount?.ToString("N2", CultureInfo.GetCultureInfo("es-AR")) ?? "—";

    public static string Count(int? count) => count?.ToString("N0", CultureInfo.GetCultureInfo("es-AR")) ?? "—";
}
