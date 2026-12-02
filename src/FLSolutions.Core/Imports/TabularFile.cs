using System.Globalization;
using System.Text;
using ClosedXML.Excel;
using FLSolutions.Core.Common;

namespace FLSolutions.Core.Imports;

/// <summary>
/// Una celda tal como vino. En Excel las fechas y los números llegan ya tipados y no dependen del formato
/// elegido en el mapeo; en CSV todo es texto.
/// </summary>
public readonly record struct Cell(string? Text, DateTime? Date = null, decimal? Number = null)
{
    public static readonly Cell Empty = new(null);
    public bool IsEmpty => string.IsNullOrWhiteSpace(Text) && Date is null && Number is null;
}

/// <summary>Una fila de datos con el número de fila que ve el cliente al abrir su archivo.</summary>
public sealed record TabularRow(int RowNumber, IReadOnlyList<Cell> Cells);

/// <summary>Archivo de reservas leído: encabezados y filas. No interpreta nada todavía.</summary>
public sealed record TabularFile(IReadOnlyList<string> Headers, IReadOnlyList<TabularRow> Rows)
{
    public int IndexOf(string header)
    {
        for (var i = 0; i < Headers.Count; i++)
            if (string.Equals(Headers[i], header, StringComparison.OrdinalIgnoreCase))
                return i;
        return -1;
    }

    /// <summary>Hasta <paramref name="max"/> valores distintos y no vacíos de una columna, en orden de aparición.</summary>
    public IReadOnlyList<string> DistinctValues(string header, int max = 50)
    {
        var index = IndexOf(header);
        var values = new List<string>();
        if (index < 0) return values;

        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var row in Rows)
        {
            var text = index < row.Cells.Count ? row.Cells[index].Text?.Trim() : null;
            if (string.IsNullOrEmpty(text) || !seen.Add(text)) continue;
            values.Add(text);
            if (values.Count >= max) break;
        }

        return values;
    }
}

public static class TabularReader
{
    public const long MaxFileBytes = 10 * 1024 * 1024;
    public const int MaxRows = 50_000;
    public const int MaxColumns = 200;

    private const string UnreadableMessage =
        "No pudimos leer el archivo. Exportalo de nuevo como CSV o XLSX y volvé a subirlo.";

    /// <summary>Lee un <c>.csv</c> o <c>.xlsx</c>. Cualquier otro formato se rechaza con un mensaje que dice qué hacer.</summary>
    public static OpResult<TabularFile> Read(Stream content, string fileName)
    {
        var extension = Path.GetExtension(fileName).ToLowerInvariant();
        try
        {
            return extension switch
            {
                ".csv" => Finish(ReadCsv(content)),
                ".xlsx" => Finish(ReadXlsx(content)),
                ".xls" => OpResult<TabularFile>.Fail(
                    "Los archivos .xls (Excel viejo) no se pueden leer. Abrilo en Excel, elegí «Guardar como» → «Libro de Excel (.xlsx)» y subí ese."),
                _ => OpResult<TabularFile>.Fail("Solo aceptamos archivos .csv o .xlsx."),
            };
        }
        catch (TooLargeException ex)
        {
            return OpResult<TabularFile>.Fail(ex.Message);
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // Archivo dañado, con contraseña o con otra extensión de la que dice tener.
            return OpResult<TabularFile>.Fail(UnreadableMessage);
        }
    }

    private static OpResult<TabularFile> Finish(List<(int RowNumber, List<Cell> Cells)> rows)
    {
        // El encabezado es la primera fila con al menos dos celdas con texto: algunos exports traen un título arriba.
        var headerIndex = rows.FindIndex(r => r.Cells.Count(c => !c.IsEmpty) >= 2);
        if (headerIndex < 0)
            return OpResult<TabularFile>.Fail("El archivo está vacío o no tiene una fila de encabezados con los nombres de las columnas.");

        var headerCells = rows[headerIndex].Cells;
        var width = headerCells.FindLastIndex(c => !c.IsEmpty) + 1;
        if (width > MaxColumns)
            return OpResult<TabularFile>.Fail($"El archivo tiene demasiadas columnas (máximo {MaxColumns}).");

        var headers = new List<string>(width);
        var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (var i = 0; i < width; i++)
        {
            var name = CellText(headerCells[i])?.Trim();
            if (string.IsNullOrEmpty(name)) name = $"Columna {i + 1}";
            var unique = name;
            for (var n = 2; !used.Add(unique); n++) unique = $"{name} ({n})";
            headers.Add(unique);
        }

        var data = new List<TabularRow>();
        foreach (var (rowNumber, cells) in rows.Skip(headerIndex + 1))
        {
            if (cells.Take(width).All(c => c.IsEmpty)) continue;
            var padded = new Cell[width];
            for (var i = 0; i < width; i++) padded[i] = i < cells.Count ? cells[i] : Cell.Empty;
            data.Add(new TabularRow(rowNumber, padded));
        }

        if (data.Count == 0)
            return OpResult<TabularFile>.Fail("El archivo tiene encabezados pero ninguna fila con reservas.");

        return OpResult<TabularFile>.Success(new TabularFile(headers, data));
    }

    private static string? CellText(Cell cell)
        => cell.Text ?? cell.Date?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) ?? cell.Number?.ToString(CultureInfo.InvariantCulture);

    private static List<(int, List<Cell>)> ReadCsv(Stream content)
    {
        using var buffer = new MemoryStream();
        content.CopyTo(buffer);
        var text = Decode(buffer.ToArray());

        var delimiter = DetectDelimiter(text);
        var rows = new List<(int, List<Cell>)>();
        var cells = new List<Cell>();
        var field = new StringBuilder();
        var inQuotes = false;
        var record = 1; // número de registro: coincide con la fila que ve el cliente al abrir el CSV en Excel

        void EndField()
        {
            var value = field.ToString().Trim();
            cells.Add(value.Length == 0 ? Cell.Empty : new Cell(value));
            field.Clear();
        }

        void EndRecord()
        {
            EndField();
            if (rows.Count > MaxRows) throw new TooLargeException();
            rows.Add((record++, cells));
            cells = [];
        }

        for (var i = 0; i < text.Length; i++)
        {
            var ch = text[i];
            if (inQuotes)
            {
                if (ch != '"') field.Append(ch);
                else if (i + 1 < text.Length && text[i + 1] == '"') { field.Append('"'); i++; } // comilla escapada
                else inQuotes = false;
            }
            else if (ch == '"') inQuotes = true;
            else if (ch == delimiter) EndField();
            else if (ch == '\n') EndRecord();
            else if (ch != '\r') field.Append(ch);
        }

        if (field.Length > 0 || cells.Count > 0) EndRecord();
        return rows;
    }

    /// <summary>UTF-8 si es válido (con o sin BOM); si no, Windows-1252, que es como Excel guarda los CSV en español.</summary>
    private static string Decode(byte[] bytes)
    {
        try
        {
            return new UTF8Encoding(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true)
                .GetString(bytes).TrimStart('﻿');
        }
        catch (DecoderFallbackException)
        {
            Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
            return Encoding.GetEncoding(1252).GetString(bytes);
        }
    }

    /// <summary>
    /// El separador es el que más aparece en alguna de las primeras líneas (la primera puede ser un título).
    /// Excel en español usa punto y coma.
    /// </summary>
    private static char DetectDelimiter(string text)
    {
        var firstLines = text.Split('\n', 11).Take(10).ToList();
        return new[] { ';', ',', '\t', '|' }
            .OrderByDescending(c => firstLines.Max(line => line.Count(ch => ch == c)))
            .First();
    }

    private static List<(int, List<Cell>)> ReadXlsx(Stream content)
    {
        using var workbook = new XLWorkbook(content);
        // La plantilla de FL tiene una hoja de instrucciones: los datos están en "Reservas". Si no existe, la primera.
        var sheet = workbook.Worksheets.FirstOrDefault(w => string.Equals(w.Name, FlTemplate.SheetName, StringComparison.OrdinalIgnoreCase))
                    ?? workbook.Worksheets.First();

        var rows = new List<(int, List<Cell>)>();
        var range = sheet.RangeUsed();
        if (range is null) return rows;
        if (range.RowCount() > MaxRows + 50) throw new TooLargeException();

        var lastColumn = Math.Min(range.LastColumn().ColumnNumber(), MaxColumns + 1);
        foreach (var row in range.Rows())
        {
            var cells = new List<Cell>(lastColumn);
            for (var column = 1; column <= lastColumn; column++)
                cells.Add(ReadCell(sheet.Cell(row.RowNumber(), column)));
            rows.Add((row.RowNumber(), cells));
        }

        return rows;
    }

    private static Cell ReadCell(IXLCell cell)
    {
        if (cell.IsEmpty()) return Cell.Empty;
        var value = cell.Value;
        if (value.IsDateTime) return new Cell(null, Date: value.GetDateTime());
        if (value.IsNumber)
        {
            var number = value.GetNumber();
            return double.IsFinite(number) ? new Cell(null, Number: (decimal)number) : Cell.Empty;
        }

        if (value.IsError) return Cell.Empty;
        var text = value.ToString(CultureInfo.InvariantCulture);
        return string.IsNullOrWhiteSpace(text) ? Cell.Empty : new Cell(text.Trim());
    }

    private sealed class TooLargeException()
        : Exception($"El archivo tiene más de {MaxRows:N0} filas. Dividilo en archivos más chicos (por ejemplo, uno por año) y subilos de a uno.");
}
