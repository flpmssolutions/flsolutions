using ClosedXML.Excel;

namespace FLSolutions.Core.Imports;

/// <summary>
/// La plantilla propia de FL: un formato fijo que el sistema reconoce sin pasar por la pantalla de mapeo.
/// Es el primer lector, y el formato al que la IA va a convertir cualquier otro archivo.
/// </summary>
public static class FlTemplate
{
    public const string SheetName = "Reservas";
    public const string MappingName = "Plantilla FL";
    public const string FileName = "plantilla-reservas-fl.xlsx";

    /// <summary>Encabezado de la plantilla → dato canónico, en el orden en que aparecen.</summary>
    public static readonly IReadOnlyList<(string Header, string Field, bool Required, string Example, string Help)> Columns =
    [
        ("N° de reserva", CanonicalFields.ReservationId, true, "HM3X9K2PQ", "El código de la reserva. No se puede repetir."),
        ("Unidad", CanonicalFields.Unit, true, "Cabaña 1", "El nombre de la unidad tal como la cargaste en el portal, o el título del anuncio si lo vinculaste."),
        ("Estado", CanonicalFields.Status, true, "Confirmada", "Confirmada, Alojada, Completada, Cancelada o No-show."),
        ("Check-in", CanonicalFields.CheckIn, true, "15/01/2027", "Fecha de entrada, día/mes/año."),
        ("Check-out", CanonicalFields.CheckOut, true, "18/01/2027", "Fecha de salida, día/mes/año."),
        ("Moneda", CanonicalFields.Currency, true, "ARS", "Código de tres letras: ARS, USD, EUR…"),
        ("Monto total", CanonicalFields.Total, true, "300000", "Lo que pagó el huésped por toda la reserva. Sin símbolo de moneda."),
        ("Canal", CanonicalFields.Channel, false, "Airbnb", "Airbnb, Booking o Directo. Vacío = planilla propia."),
        ("Fecha de reserva", CanonicalFields.BookedAt, false, "02/12/2026", "Cuándo se hizo la reserva."),
        ("Adultos", CanonicalFields.Adults, false, "2", "Cantidad de adultos."),
        ("Niños", CanonicalFields.Children, false, "1", "Cantidad de niños."),
        ("País del huésped", CanonicalFields.GuestCountry, false, "Argentina", "País o nacionalidad. Solo se muestra agrupado, nunca por persona."),
        ("Ciudad de origen", CanonicalFields.GuestCity, false, "Rosario", "Ciudad de donde viene."),
        ("Rango etario", CanonicalFields.AgeBand, false, "35-44", "0-17, 18-24, 25-34, 35-44, 45-54, 55-64 o 65+."),
        ("Alojamiento", CanonicalFields.Lodging, false, "270000", "La parte del total que corresponde a las noches, de toda la reserva."),
        ("Descuentos", CanonicalFields.Discount, false, "0", "Descuentos aplicados."),
        ("Impuestos", CanonicalFields.Tax, false, "30000", "Impuestos cobrados."),
        ("Comisión", CanonicalFields.Commission, false, "45000", "Lo que se quedó el canal."),
    ];

    public static readonly string HeaderSignature = TextNormalizer.HeaderSignature(Columns.Select(c => c.Header));

    /// <summary>¿El archivo tiene exactamente los encabezados de la plantilla?</summary>
    public static bool Matches(TabularFile file) => TextNormalizer.HeaderSignature(file.Headers) == HeaderSignature;

    public static MappingDefinition Mapping() => new()
    {
        Columns = Columns.ToDictionary(c => c.Field, c => c.Header, StringComparer.Ordinal),
        DateFormat = MappingDefinition.DateDmy,
        DecimalSeparator = ",",
        DefaultCurrency = null,
        DefaultSourceSystem = "spreadsheet",
        AmountsPerNight = false,
        HeaderSignature = HeaderSignature,
    };

    /// <summary>Genera la plantilla descargable: una hoja con los encabezados y una fila de ejemplo, y una hoja de instrucciones.</summary>
    public static byte[] BuildWorkbook()
    {
        using var workbook = new XLWorkbook();

        var sheet = workbook.Worksheets.Add(SheetName);
        for (var i = 0; i < Columns.Count; i++)
        {
            var (header, _, required, example, _) = Columns[i];
            var cell = sheet.Cell(1, i + 1);
            cell.Value = header;
            cell.Style.Font.Bold = true;
            cell.Style.Font.FontColor = XLColor.White;
            cell.Style.Fill.BackgroundColor = required ? XLColor.FromHtml("#D93F45") : XLColor.FromHtml("#767676");
            // Todo como texto: así Excel no cambia fechas ni quita ceros de los códigos.
            sheet.Column(i + 1).Style.NumberFormat.Format = "@";
            sheet.Cell(2, i + 1).Value = example;
            sheet.Column(i + 1).Width = Math.Max(14, header.Length + 4);
        }

        sheet.SheetView.FreezeRows(1);

        var help = workbook.Worksheets.Add("Instrucciones");
        help.Cell(1, 1).Value = "Cómo completar la plantilla";
        help.Cell(1, 1).Style.Font.Bold = true;
        help.Cell(1, 1).Style.Font.FontSize = 14;
        var notes = new[]
        {
            "Una fila por reserva, en la hoja «Reservas». No cambies los nombres de las columnas.",
            "Borrá la fila de ejemplo antes de subir el archivo.",
            "Las columnas en rojo son obligatorias; las grises, opcionales.",
            "Podés volver a subir el mismo archivo con correcciones: las reservas se actualizan por su N° de reserva, no se duplican.",
            "No agregues nombre, documento, teléfono ni email de los huéspedes: no los usamos y no se importan.",
        };
        for (var i = 0; i < notes.Length; i++) help.Cell(i + 2, 1).Value = notes[i];

        var top = notes.Length + 4;
        help.Cell(top, 1).Value = "Columna";
        help.Cell(top, 2).Value = "¿Obligatoria?";
        help.Cell(top, 3).Value = "Qué va";
        help.Cell(top, 4).Value = "Ejemplo";
        help.Range(top, 1, top, 4).Style.Font.Bold = true;
        for (var i = 0; i < Columns.Count; i++)
        {
            var (header, _, required, example, text) = Columns[i];
            help.Cell(top + 1 + i, 1).Value = header;
            help.Cell(top + 1 + i, 2).Value = required ? "Sí" : "No";
            help.Cell(top + 1 + i, 3).Value = text;
            help.Cell(top + 1 + i, 4).Value = example;
        }

        help.Column(1).Width = 22;
        help.Column(2).Width = 14;
        help.Column(3).Width = 90;
        help.Column(4).Width = 18;

        using var stream = new MemoryStream();
        workbook.SaveAs(stream);
        return stream.ToArray();
    }
}
