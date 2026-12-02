using System.Globalization;

namespace FLSolutions.Core.Imports;

/// <summary>
/// Propone un mapeo mirando los nombres de las columnas y una muestra de los datos. Es una sugerencia: el
/// administrador la revisa y la aprueba. En el mes 4 esto lo reemplaza la IA; la pantalla y el resultado son los mismos.
/// </summary>
public static class MappingSuggester
{
    public static MappingDefinition Suggest(TabularFile file, string? defaultCurrency, string defaultSourceSystem = "spreadsheet")
    {
        var mapping = new MappingDefinition
        {
            DefaultCurrency = defaultCurrency,
            DefaultSourceSystem = defaultSourceSystem,
            HeaderSignature = TextNormalizer.HeaderSignature(file.Headers),
        };

        var available = file.Headers
            .Where(h => !PersonalData.IsPersonal(h))
            .Select(h => (Header: h, Normalized: TextNormalizer.Normalize(h)))
            .ToList();

        // Primero las coincidencias exactas de todos los campos; después las parciales, y solo con sinónimos de
        // varias palabras: "reserva" suelto dentro de "Fecha reserva" no alcanza para decidir que es el N° de reserva.
        foreach (var exact in new[] { true, false })
        {
            foreach (var field in CanonicalFields.All)
            {
                if (mapping.Columns.ContainsKey(field.Key)) continue;
                var match = available.FirstOrDefault(a => field.Synonyms.Any(s => exact ? a.Normalized == s : s.Contains(' ') && a.Normalized.Contains(s)));
                if (match.Header is null) continue;
                mapping.Columns[field.Key] = match.Header;
                available.Remove(match);
            }
        }

        mapping.DateFormat = DetectDateFormat(file, mapping);
        mapping.DecimalSeparator = DetectDecimalSeparator(file, mapping);

        if (mapping.ColumnFor(CanonicalFields.Status) is { } statusColumn)
        {
            foreach (var value in file.DistinctValues(statusColumn))
                if (KnownValues.Status(value) is { } code)
                    mapping.StatusMap[value] = code;
        }

        if (mapping.ColumnFor(CanonicalFields.Channel) is { } channelColumn)
        {
            foreach (var value in file.DistinctValues(channelColumn))
                if (KnownValues.Channel(value) is { } code)
                    mapping.ChannelMap[value] = code;
        }

        return mapping;
    }

    /// <summary>Si alguna fecha tiene un 13 o más en la primera posición es día/mes; si lo tiene en la segunda, mes/día.</summary>
    private static string DetectDateFormat(TabularFile file, MappingDefinition mapping)
    {
        foreach (var field in new[] { CanonicalFields.CheckIn, CanonicalFields.CheckOut, CanonicalFields.BookedAt })
        {
            if (mapping.ColumnFor(field) is not { } column) continue;
            foreach (var value in file.DistinctValues(column, 200))
            {
                var parts = value.Split(' ', 'T')[0].Split('/', '-', '.');
                if (parts.Length != 3) continue;
                if (parts[0].Length == 4) return MappingDefinition.DateYmd;
                if (int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var first) && first > 12) return MappingDefinition.DateDmy;
                if (int.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var second) && second > 12) return MappingDefinition.DateMdy;
            }
        }

        return MappingDefinition.DateDmy;
    }

    /// <summary>"1.234,50" usa coma decimal; "1,234.50" usa punto. Se decide por el último separador de cada monto.</summary>
    private static string DetectDecimalSeparator(TabularFile file, MappingDefinition mapping)
    {
        int comma = 0, dot = 0;
        foreach (var field in new[] { CanonicalFields.Total, CanonicalFields.Lodging, CanonicalFields.Commission, CanonicalFields.Tax })
        {
            if (mapping.ColumnFor(field) is not { } column) continue;
            foreach (var value in file.DistinctValues(column, 200))
            {
                var lastComma = value.LastIndexOf(',');
                var lastDot = value.LastIndexOf('.');
                if (lastComma < 0 && lastDot < 0) continue;
                var last = Math.Max(lastComma, lastDot);
                var decimals = value.Length - last - 1;
                // Tres dígitos después del único separador suele ser separador de miles ("1.500"), no decimal.
                if (decimals == 3 && (lastComma < 0 || lastDot < 0)) { if (lastComma > lastDot) dot++; else comma++; continue; }
                if (lastComma > lastDot) comma++; else dot++;
            }
        }

        return dot > comma ? "." : ",";
    }
}

/// <summary>Problemas de un mapeo que impiden usarlo. Sin columna de N° de reserva la carga se rechaza siempre.</summary>
public static class MappingValidator
{
    public const string MissingSourceIdMessage =
        "Indicá qué columna del archivo tiene el número o código de reserva. Sin ese dato no podemos evitar duplicados y la carga no se puede procesar.";

    public static IReadOnlyList<string> Validate(MappingDefinition mapping, TabularFile file, IReadOnlyCollection<string> sourceSystemCodes)
    {
        var errors = new List<string>();

        if (mapping.ColumnFor(CanonicalFields.ReservationId) is null)
            errors.Add(MissingSourceIdMessage);

        foreach (var field in CanonicalFields.All.Where(f => f.Required && f.Key != CanonicalFields.ReservationId))
            if (mapping.ColumnFor(field.Key) is null)
                errors.Add($"Falta indicar la columna de «{field.Label}».");

        if (mapping.ColumnFor(CanonicalFields.Currency) is null && string.IsNullOrWhiteSpace(mapping.DefaultCurrency))
            errors.Add("Indicá la columna de la moneda o elegí una moneda por defecto.");
        if (!string.IsNullOrWhiteSpace(mapping.DefaultCurrency) && !Config.ConfigCatalog.IsCurrency(mapping.DefaultCurrency))
            errors.Add("La moneda por defecto no es de la lista.");

        if (mapping.ColumnFor(CanonicalFields.Total) is null && mapping.ColumnFor(CanonicalFields.Lodging) is null)
            errors.Add("Indicá al menos una columna de montos: «Monto total» o «Alojamiento».");

        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var (field, header) in mapping.Columns)
        {
            if (string.IsNullOrWhiteSpace(header)) continue;
            var label = CanonicalFields.All.FirstOrDefault(f => f.Key == field)?.Label;
            if (label is null) { errors.Add("El mapeo tiene un dato desconocido."); continue; }
            if (file.IndexOf(header) < 0) errors.Add($"La columna «{header}» no está en el archivo.");
            else if (PersonalData.IsPersonal(header)) errors.Add($"La columna «{header}» tiene datos personales y no se puede importar.");
            if (!used.Add(header)) errors.Add($"La columna «{header}» está asignada a más de un dato.");
        }

        if (mapping.DateFormat is not (MappingDefinition.DateDmy or MappingDefinition.DateMdy or MappingDefinition.DateYmd))
            errors.Add("Elegí cómo vienen las fechas.");
        if (mapping.DecimalSeparator is not ("," or "."))
            errors.Add("Elegí el separador decimal.");
        if (!sourceSystemCodes.Contains(mapping.DefaultSourceSystem))
            errors.Add("Elegí de qué canal es el archivo.");
        if (mapping.StatusMap.Values.Any(code => !KnownValues.IsStatusCode(code)))
            errors.Add("Hay un estado traducido a un valor que no existe.");
        if (mapping.ChannelMap.Values.Any(code => !sourceSystemCodes.Contains(code)))
            errors.Add("Hay un canal traducido a un valor que no existe.");

        return errors;
    }
}
