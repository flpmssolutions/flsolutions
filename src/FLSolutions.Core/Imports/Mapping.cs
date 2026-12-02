using System.Globalization;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace FLSolutions.Core.Imports;

/// <summary>Un dato de la reserva que el sistema sabe guardar. No hay campos para datos personales del huésped.</summary>
public sealed record CanonicalField(string Key, string Label, bool Required, string Help, params string[] Synonyms);

public static class CanonicalFields
{
    public const string ReservationId = "source_reservation_id";
    public const string Unit = "source_unit_ref";
    public const string Status = "status";
    public const string CheckIn = "check_in";
    public const string CheckOut = "check_out";
    public const string Currency = "currency";
    public const string Total = "total_amount";
    public const string Channel = "channel";
    public const string BookedAt = "booked_at_source";
    public const string Adults = "adults";
    public const string Children = "children";
    public const string GuestCountry = "guest_country_code";
    public const string GuestCity = "guest_origin_city";
    public const string AgeBand = "age_band_code";
    public const string Lodging = "lodging_amount";
    public const string Discount = "discount_amount";
    public const string Tax = "tax_amount";
    public const string Commission = "commission_amount";

    public static readonly IReadOnlyList<CanonicalField> All =
    [
        new(ReservationId, "N° de reserva", true, "El código que identifica cada reserva. Evita duplicados al volver a subir.",
            "n de reserva", "nro de reserva", "numero de reserva", "codigo de confirmacion", "codigo de reserva", "confirmation code",
            "reservation number", "booking number", "book number", "id reserva", "reservation id", "reserva"),
        new(Unit, "Unidad", true, "El nombre de la unidad o el título del anuncio.",
            "unidad", "anuncio", "nombre del anuncio", "listing", "habitacion", "room", "unit", "unit type", "tipo de unidad", "propiedad"),
        new(Status, "Estado", true, "Confirmada, cancelada, etc.",
            "estado", "status", "estado de la reserva"),
        new(CheckIn, "Check-in", true, "Fecha de entrada.",
            "check in", "checkin", "fecha de entrada", "entrada", "llegada", "arrival", "fecha de inicio", "start date", "inicio"),
        new(CheckOut, "Check-out", true, "Fecha de salida.",
            "check out", "checkout", "fecha de salida", "salida", "departure", "fecha de finalizacion", "end date", "fin"),
        new(Currency, "Moneda", false, "ARS, USD… Si el archivo no la trae, elegí una moneda por defecto.",
            "moneda", "currency", "divisa"),
        new(Total, "Monto total", false, "Lo que pagó el huésped por toda la reserva.",
            "monto total", "total", "importe total", "precio total", "total price", "price", "importe", "amount", "ingresos", "ganancias"),
        new(Lodging, "Alojamiento", false, "La parte del total que corresponde a las noches, sin impuestos.",
            "alojamiento", "tarifa", "monto alojamiento", "importe alojamiento", "accommodation", "room revenue"),
        new(Discount, "Descuentos", false, "Descuentos aplicados.", "descuentos", "descuento", "discount", "discounts"),
        new(Tax, "Impuestos", false, "Impuestos cobrados.", "impuestos", "impuesto", "tax", "taxes", "iva"),
        new(Commission, "Comisión", false, "Lo que se queda el canal.",
            "comision", "commission", "tarifa de servicio", "service fee", "host fee", "comision del anfitrion"),
        new(Channel, "Canal", false, "Airbnb, Booking… Si el archivo es de un solo canal, elegilo más abajo.",
            "canal", "channel", "origen", "fuente", "source", "plataforma"),
        new(BookedAt, "Fecha de reserva", false, "Cuándo se hizo la reserva. Sirve para calcular la anticipación.",
            "fecha de reserva", "reservado el", "reservada", "booked", "booked on", "fecha de creacion", "creada"),
        new(Adults, "Adultos", false, "Cantidad de adultos.", "adultos", "adults", "n de adultos", "numero de adultos"),
        new(Children, "Niños", false, "Cantidad de niños.", "ninos", "children", "menores", "n de ninos"),
        new(GuestCountry, "País del huésped", false, "País o nacionalidad. Solo se muestra agrupado.",
            "pais del huesped", "pais", "nacionalidad", "country", "guest country", "booker country"),
        new(GuestCity, "Ciudad de origen", false, "Ciudad de donde viene el huésped.", "ciudad de origen", "ciudad", "city"),
        new(AgeBand, "Rango etario", false, "Rango de edad (o la edad: guardamos solo el rango).",
            "rango etario", "rango de edad", "edad", "age"),
    ];

    public static CanonicalField Get(string key) => All.First(f => f.Key == key);
}

/// <summary>
/// Cómo leer un formato de archivo: qué columna es cada dato, cómo vienen las fechas y los números, y cómo se
/// traducen los estados y los canales. Se guarda como JSON en <c>ops.mapping_version.column_map</c>, que es inmutable.
/// </summary>
public sealed class MappingDefinition
{
    public const string DateDmy = "dmy";
    public const string DateMdy = "mdy";
    public const string DateYmd = "ymd";

    /// <summary>Dato canónico → encabezado del archivo.</summary>
    public Dictionary<string, string> Columns { get; set; } = new(StringComparer.Ordinal);

    public string DateFormat { get; set; } = DateDmy;
    public string DecimalSeparator { get; set; } = ",";
    public string? DefaultCurrency { get; set; }

    /// <summary>Canal de las filas que no traen uno (o de todo el archivo si no hay columna de canal).</summary>
    public string DefaultSourceSystem { get; set; } = "spreadsheet";

    /// <summary>Los montos de alojamiento, descuentos, impuestos y comisión vienen por noche (el total sigue siendo de toda la reserva).</summary>
    public bool AmountsPerNight { get; set; }

    /// <summary>Valor del archivo → estado del catálogo (<c>confirmed</c>, <c>cancelled</c>…).</summary>
    public Dictionary<string, string> StatusMap { get; set; } = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Valor del archivo → código de canal.</summary>
    public Dictionary<string, string> ChannelMap { get; set; } = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>Huella de los encabezados del archivo con el que se armó: un archivo con los mismos encabezados usa este mapeo solo.</summary>
    public string HeaderSignature { get; set; } = "";

    public string? ColumnFor(string field) => Columns.TryGetValue(field, out var header) && !string.IsNullOrWhiteSpace(header) ? header : null;

    private static readonly JsonSerializerOptions Json = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    public string ToJson() => JsonSerializer.Serialize(this, Json);

    public static MappingDefinition FromJson(string json)
    {
        var mapping = JsonSerializer.Deserialize<MappingDefinition>(json, Json) ?? new MappingDefinition();
        // El JSON no conserva los comparadores: se rearman para que los valores coincidan sin importar mayúsculas.
        mapping.StatusMap = new Dictionary<string, string>(mapping.StatusMap, StringComparer.OrdinalIgnoreCase);
        mapping.ChannelMap = new Dictionary<string, string>(mapping.ChannelMap, StringComparer.OrdinalIgnoreCase);
        return mapping;
    }
}

/// <summary>Normalización de textos para comparar encabezados y valores sin que importen tildes, mayúsculas ni signos.</summary>
public static partial class TextNormalizer
{
    public static string Normalize(string? value)
    {
        if (string.IsNullOrWhiteSpace(value)) return "";
        var decomposed = value.Trim().ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var builder = new StringBuilder(decomposed.Length);
        foreach (var ch in decomposed)
        {
            var category = CharUnicodeInfo.GetUnicodeCategory(ch);
            if (category == UnicodeCategory.NonSpacingMark) continue;
            builder.Append(char.IsLetterOrDigit(ch) ? ch : ' ');
        }

        return Spaces().Replace(builder.ToString(), " ").Trim();
    }

    /// <summary>Huella de un conjunto de encabezados: los mismos encabezados, en cualquier orden, dan la misma huella.</summary>
    public static string HeaderSignature(IEnumerable<string> headers)
        => string.Join("|", headers.Select(Normalize).Where(h => h.Length > 0).OrderBy(h => h, StringComparer.Ordinal));

    [GeneratedRegex(@"\s+")]
    private static partial Regex Spaces();
}

/// <summary>Columnas que identifican a una persona. No tienen destino en el sistema y no se pueden mapear.</summary>
public static partial class PersonalData
{
    private static readonly HashSet<string> ExactNames = new(StringComparer.Ordinal)
    {
        "huesped", "guest", "nombre", "name", "nombre completo", "full name", "cliente", "pasajero", "titular",
        "booked by", "guest name", "guest names", "guest name s", "nombre y apellido", "contacto",
    };

    public static bool IsPersonal(string header)
    {
        var normalized = TextNormalizer.Normalize(header);
        if (normalized.Length == 0) return false;
        if (ExactNames.Contains(normalized)) return true;
        if (Identifiers().IsMatch(normalized)) return true;
        return NameWords().IsMatch(normalized) && PersonWords().IsMatch(normalized);
    }

    [GeneratedRegex(@"\b(apellido|apellidos|surname|last name|first name|email|e mail|mail|correo|telefono|tel|phone|celular|movil|whatsapp|dni|documento|pasaporte|passport|cuit|cuil|direccion|address|domicilio|nacimiento|birth|birthday)\b")]
    private static partial Regex Identifiers();

    [GeneratedRegex(@"\b(nombre|nombres|name|names|titular|contacto|datos)\b")]
    private static partial Regex NameWords();

    [GeneratedRegex(@"\b(huesped|huespedes|guest|guests|cliente|pasajero|pasajeros|titular|booker|contacto)\b")]
    private static partial Regex PersonWords();
}

/// <summary>Traducciones conocidas de estados y canales, para sugerir en el mapeo y para valores nuevos en archivos posteriores.</summary>
public static class KnownValues
{
    public static readonly IReadOnlyList<(string Code, string Name)> Statuses =
    [
        ("confirmed", "Confirmada"), ("in_house", "Alojada (in-house)"), ("completed", "Completada"),
        ("cancelled", "Cancelada"), ("no_show", "No se presentó (no-show)"),
    ];

    private static readonly Dictionary<string, string> StatusSynonyms = new(StringComparer.Ordinal)
    {
        ["confirmada"] = "confirmed", ["confirmado"] = "confirmed", ["confirmed"] = "confirmed", ["aceptada"] = "confirmed",
        ["accepted"] = "confirmed", ["ok"] = "confirmed", ["reservada"] = "confirmed", ["booked"] = "confirmed", ["activa"] = "confirmed",
        ["proxima"] = "confirmed", ["upcoming"] = "confirmed", ["futura"] = "confirmed",
        ["alojada"] = "in_house", ["alojado"] = "in_house", ["in house"] = "in_house", ["inhouse"] = "in_house",
        ["checked in"] = "in_house", ["en curso"] = "in_house", ["hospedada"] = "in_house", ["hospedado"] = "in_house", ["currently hosting"] = "in_house",
        ["completada"] = "completed", ["completado"] = "completed", ["completed"] = "completed", ["finalizada"] = "completed",
        ["finalizado"] = "completed", ["checked out"] = "completed", ["pasada"] = "completed", ["past guest"] = "completed", ["terminada"] = "completed",
        ["cancelada"] = "cancelled", ["cancelado"] = "cancelled", ["cancelled"] = "cancelled", ["canceled"] = "cancelled",
        ["cancelada por el huesped"] = "cancelled", ["cancelada por el anfitrion"] = "cancelled", ["cancelled by guest"] = "cancelled",
        ["canceled by guest"] = "cancelled", ["cancelled by host"] = "cancelled", ["canceled by host"] = "cancelled", ["anulada"] = "cancelled",
        ["no show"] = "no_show", ["noshow"] = "no_show", ["no se presento"] = "no_show", ["ausente"] = "no_show",
    };

    private static readonly Dictionary<string, string> ChannelSynonyms = new(StringComparer.Ordinal)
    {
        ["airbnb"] = "airbnb", ["air bnb"] = "airbnb",
        ["booking"] = "booking", ["booking com"] = "booking",
        ["arion"] = "arion", ["opera"] = "opera",
        ["directo"] = "other", ["directa"] = "other", ["direct"] = "other", ["web"] = "other", ["telefono"] = "other",
        ["whatsapp"] = "other", ["mostrador"] = "other", ["particular"] = "other", ["otro"] = "other", ["otra"] = "other", ["other"] = "other",
    };

    public static string? Status(string? raw)
        => StatusSynonyms.GetValueOrDefault(TextNormalizer.Normalize(raw));

    public static string? Channel(string? raw)
        => ChannelSynonyms.GetValueOrDefault(TextNormalizer.Normalize(raw));

    public static bool IsStatusCode(string? code) => Statuses.Any(s => s.Code == code);
}
