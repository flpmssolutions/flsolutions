using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace FLSolutions.Core.Imports;

/// <summary>Una fila lista para <c>staging.reservation</c>. No lleva ningún dato personal del huésped.</summary>
public sealed record StagingRow
{
    public int SourceRowNumber { get; init; }
    public byte[] RowHash { get; init; } = [];
    public string SourceSystemCode { get; init; } = "";
    public string? SourceReservationId { get; init; }
    public string? SourceUnitRef { get; init; }
    public string? SourceStatusRaw { get; init; }
    public string? StatusCode { get; init; }
    public DateTime? BookedAtSource { get; init; }
    public DateOnly? CheckIn { get; init; }
    public DateOnly? CheckOut { get; init; }
    public byte? Adults { get; init; }
    public byte? Children { get; init; }
    public string? GuestCountryCode { get; init; }
    public string? GuestOriginCity { get; init; }
    public string? AgeBandCode { get; init; }
    public string? Currency { get; init; }
    public decimal? TotalAmount { get; init; }
    public decimal? LodgingAmount { get; init; }
    public decimal? DiscountAmount { get; init; }
    public decimal? TaxAmount { get; init; }
    public decimal? CommissionAmount { get; init; }
    public bool NightlyRateProvided { get; init; }
}

/// <summary>Un valor que no se pudo interpretar. Solo fila, columna y código: nunca el valor.</summary>
public sealed record ParseError(int SourceRowNumber, string ColumnName, string ErrorCode)
{
    public const string InvalidDate = "invalid_date";
    public const string InvalidAmount = "invalid_amount";
}

public sealed record AgeBand(string Code, int MinAge, int? MaxAge);

/// <summary>Catálogos de la base que hacen falta para convertir: países y rangos etarios.</summary>
public sealed record ConversionCatalogs(IReadOnlyDictionary<string, string> CountryCodeByName, IReadOnlyList<AgeBand> AgeBands)
{
    public static readonly ConversionCatalogs Empty = new(new Dictionary<string, string>(), []);

    public static ConversionCatalogs Create(IEnumerable<(string Code, string Name)> countries, IEnumerable<AgeBand> ageBands)
    {
        var byName = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var (code, name) in countries)
        {
            byName[TextNormalizer.Normalize(code)] = code.ToUpperInvariant();
            byName[TextNormalizer.Normalize(name)] = code.ToUpperInvariant();
        }

        return new ConversionCatalogs(byName, ageBands.ToList());
    }
}

public sealed record ConversionResult(IReadOnlyList<StagingRow> Rows, IReadOnlyList<ParseError> Errors);

/// <summary>Convierte las filas del archivo a filas de staging según un mapeo. Función pura: no toca la base.</summary>
public static class RowConverter
{
    /// <summary>Moneda que no se pudo reconocer: no son tres letras, así que la validación la rechaza como moneda inválida.</summary>
    public const string UnknownCurrency = "???";

    private static readonly string[] DmyFormats = ["d/M/yyyy", "d-M-yyyy", "d.M.yyyy", "d/M/yy", "d-M-yy"];
    private static readonly string[] MdyFormats = ["M/d/yyyy", "M-d-yyyy", "M.d.yyyy", "M/d/yy", "M-d-yy"];
    private static readonly string[] YmdFormats = ["yyyy-M-d", "yyyy/M/d", "yyyy.M.d"];
    private static readonly string[] TimeFormats = ["H:mm", "H:mm:ss", "h:mm tt", "h:mm:ss tt", "HH:mm:ss.fff"];

    public static ConversionResult Convert(TabularFile file, MappingDefinition mapping, ConversionCatalogs catalogs, int? maxRows = null)
    {
        var index = CanonicalFields.All.ToDictionary(
            f => f.Key,
            f => mapping.ColumnFor(f.Key) is { } header ? file.IndexOf(header) : -1);

        var rows = new List<StagingRow>();
        var errors = new List<ParseError>();

        foreach (var row in maxRows is null ? file.Rows : file.Rows.Take(maxRows.Value))
        {
            Cell At(string field) => index[field] >= 0 ? row.Cells[index[field]] : Cell.Empty;

            // Una fila sin nada en las columnas mapeadas es relleno (totales, líneas en blanco): se saltea.
            if (index.Values.Where(i => i >= 0).All(i => row.Cells[i].IsEmpty)) continue;

            DateOnly? Date(string field)
            {
                var cell = At(field);
                if (cell.IsEmpty) return null;
                var parsed = ParseDateTime(cell, mapping.DateFormat);
                if (parsed is null) errors.Add(new ParseError(row.RowNumber, field, ParseError.InvalidDate));
                return parsed is null ? null : DateOnly.FromDateTime(parsed.Value);
            }

            decimal? Amount(string field)
            {
                var cell = At(field);
                if (cell.IsEmpty) return null;
                var parsed = ParseAmount(cell, mapping.DecimalSeparator);
                if (parsed is null) errors.Add(new ParseError(row.RowNumber, field, ParseError.InvalidAmount));
                return parsed;
            }

            DateTime? bookedAt = null;
            if (!At(CanonicalFields.BookedAt).IsEmpty)
            {
                bookedAt = ParseDateTime(At(CanonicalFields.BookedAt), mapping.DateFormat);
                if (bookedAt is null) errors.Add(new ParseError(row.RowNumber, CanonicalFields.BookedAt, ParseError.InvalidDate));
            }

            var statusRaw = Text(At(CanonicalFields.Status), 100);
            var channelRaw = Text(At(CanonicalFields.Channel), 100);

            var staging = new StagingRow
            {
                SourceRowNumber = row.RowNumber,
                SourceSystemCode = ResolveChannel(channelRaw, mapping),
                SourceReservationId = Text(At(CanonicalFields.ReservationId), 100),
                SourceUnitRef = Text(At(CanonicalFields.Unit), 200),
                SourceStatusRaw = statusRaw,
                StatusCode = ResolveStatus(statusRaw, mapping),
                BookedAtSource = bookedAt,
                CheckIn = Date(CanonicalFields.CheckIn),
                CheckOut = Date(CanonicalFields.CheckOut),
                Adults = Count(At(CanonicalFields.Adults)),
                Children = Count(At(CanonicalFields.Children)),
                GuestCountryCode = Country(At(CanonicalFields.GuestCountry), catalogs),
                GuestOriginCity = Text(At(CanonicalFields.GuestCity), 100),
                AgeBandCode = Age(At(CanonicalFields.AgeBand), catalogs),
                Currency = ResolveCurrency(At(CanonicalFields.Currency), mapping),
                TotalAmount = Amount(CanonicalFields.Total),
                LodgingAmount = Amount(CanonicalFields.Lodging),
                DiscountAmount = Amount(CanonicalFields.Discount),
                TaxAmount = Amount(CanonicalFields.Tax),
                CommissionAmount = Amount(CanonicalFields.Commission),
                NightlyRateProvided = mapping.AmountsPerNight,
            };

            rows.Add(staging with { RowHash = Hash(staging) });
        }

        return new ConversionResult(rows, errors);
    }

    private static string? Text(Cell cell, int maxLength)
    {
        var text = cell.Text?.Trim()
                   ?? cell.Number?.ToString(CultureInfo.InvariantCulture)
                   ?? cell.Date?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        if (string.IsNullOrEmpty(text)) return null;
        return text.Length <= maxLength ? text : text[..maxLength];
    }

    public static DateTime? ParseDateTime(Cell cell, string dateFormat)
    {
        if (cell.Date is { } typed) return typed;
        var text = cell.Text?.Trim();
        if (string.IsNullOrEmpty(text)) return null;

        var separator = text.IndexOfAny([' ', 'T']);
        var datePart = separator < 0 ? text : text[..separator];
        var timePart = separator < 0 ? null : text[(separator + 1)..].Trim().TrimEnd('Z');

        // El formato ISO (año primero) no es ambiguo: se acepta siempre, además del elegido.
        var formats = dateFormat switch
        {
            MappingDefinition.DateMdy => MdyFormats.Concat(YmdFormats),
            MappingDefinition.DateYmd => YmdFormats,
            _ => DmyFormats.Concat(YmdFormats),
        };

        if (!DateTime.TryParseExact(datePart, formats.ToArray(), CultureInfo.InvariantCulture, DateTimeStyles.None, out var date))
            return null;
        if (date.Year is < 2000 or > 2100) return null;

        if (!string.IsNullOrEmpty(timePart)
            && TimeOnly.TryParseExact(timePart, TimeFormats, CultureInfo.InvariantCulture, DateTimeStyles.None, out var time))
            return date.Add(time.ToTimeSpan());

        return date;
    }

    public static decimal? ParseAmount(Cell cell, string decimalSeparator)
    {
        if (cell.Number is { } typed) return decimal.Round(typed, 4);
        var text = cell.Text?.Trim();
        if (string.IsNullOrEmpty(text)) return null;

        var negative = text.StartsWith('-') || (text.StartsWith('(') && text.EndsWith(')'));
        var builder = new StringBuilder(text.Length);
        foreach (var ch in text)
            if (char.IsAsciiDigit(ch) || ch is ',' or '.')
                builder.Append(ch);
        if (builder.Length == 0) return null;

        var digits = builder.ToString();
        var commas = digits.Count(c => c == ',');
        var dots = digits.Count(c => c == '.');
        var decimalChar = decimalSeparator == "," ? ',' : '.';

        // Con un solo separador que no deja exactamente tres dígitos detrás ("270000.50", "99,5") no hay duda:
        // es el decimal, diga lo que diga el mapeo. "1.500" sí es ambiguo y ahí manda el separador elegido.
        if (commas + dots == 1)
        {
            var only = commas == 1 ? ',' : '.';
            var decimals = digits.Length - digits.IndexOf(only) - 1;
            if (decimals != 3) decimalChar = only;
        }

        digits = decimalChar == ','
            ? digits.Replace(".", "").Replace(',', '.')
            : digits.Replace(",", "");

        if (!decimal.TryParse(digits, NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var value)) return null;
        if (value > 99_999_999_999m) return null;
        return decimal.Round(negative ? -value : value, 4);
    }

    private static byte? Count(Cell cell)
    {
        if (cell.Number is { } number) return number is >= 0 and <= 255 && number == decimal.Truncate(number) ? (byte)number : null;
        return byte.TryParse(cell.Text?.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out var value) ? value : null;
    }

    private static string? Country(Cell cell, ConversionCatalogs catalogs)
        => catalogs.CountryCodeByName.GetValueOrDefault(TextNormalizer.Normalize(cell.Text));

    private static string? Age(Cell cell, ConversionCatalogs catalogs)
    {
        var text = cell.Text?.Trim() ?? cell.Number?.ToString(CultureInfo.InvariantCulture);
        if (string.IsNullOrEmpty(text)) return null;

        var code = catalogs.AgeBands.FirstOrDefault(b => string.Equals(b.Code, text.Replace(" ", ""), StringComparison.OrdinalIgnoreCase));
        if (code is not null) return code.Code;

        // Si viene la edad exacta se guarda solo el rango.
        if (!int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out var age)) return null;
        return catalogs.AgeBands.FirstOrDefault(b => age >= b.MinAge && (b.MaxAge is null || age <= b.MaxAge))?.Code;
    }

    private static string? ResolveStatus(string? raw, MappingDefinition mapping)
    {
        if (raw is null) return null;
        return mapping.StatusMap.TryGetValue(raw, out var mapped) ? mapped : KnownValues.Status(raw);
    }

    private static string ResolveChannel(string? raw, MappingDefinition mapping)
    {
        if (raw is null) return mapping.DefaultSourceSystem;
        if (mapping.ChannelMap.TryGetValue(raw, out var mapped)) return mapped;
        return KnownValues.Channel(raw) ?? mapping.DefaultSourceSystem;
    }

    private static string? ResolveCurrency(Cell cell, MappingDefinition mapping)
    {
        var raw = cell.Text?.Trim().ToUpperInvariant();
        if (string.IsNullOrEmpty(raw) || raw == "$") return mapping.DefaultCurrency?.ToUpperInvariant();
        if (raw.Length == 3 && raw.All(char.IsAsciiLetterUpper)) return raw;
        return raw switch
        {
            "US$" or "U$S" or "U$D" or "USD$" or "DOLARES" or "DÓLARES" or "DOLAR" or "DÓLAR" => "USD",
            "AR$" or "PESOS" or "PESO" => "ARS",
            "€" or "EUROS" or "EURO" => "EUR",
            _ => UnknownCurrency,
        };
    }

    /// <summary>Huella técnica de la fila: los mismos datos dan la misma huella, y una reserva sin cambios no se vuelve a tocar.</summary>
    private static byte[] Hash(StagingRow row)
    {
        static string D(DateOnly? date) => date?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) ?? "";
        static string N(decimal? number) => number?.ToString("0.####", CultureInfo.InvariantCulture) ?? "";

        var canonical = string.Join('\u001f',
            row.SourceSystemCode, row.SourceReservationId, row.SourceUnitRef, row.StatusCode, row.SourceStatusRaw,
            row.BookedAtSource?.ToString("yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture) ?? "",
            D(row.CheckIn), D(row.CheckOut), row.Adults?.ToString(CultureInfo.InvariantCulture), row.Children?.ToString(CultureInfo.InvariantCulture),
            row.GuestCountryCode, row.GuestOriginCity, row.AgeBandCode, row.Currency,
            N(row.TotalAmount), N(row.LodgingAmount), N(row.DiscountAmount), N(row.TaxAmount), N(row.CommissionAmount),
            row.NightlyRateProvided ? "1" : "0");
        return SHA256.HashData(Encoding.UTF8.GetBytes(canonical));
    }
}
