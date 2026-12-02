using System.Text;
using FLSolutions.Core.Files;
using FLSolutions.Core.Imports;

namespace FLSolutions.Tests.Support;

/// <summary>Archivos de reservas sintéticos para los tests de cargas. Los nombres empiezan con "TEST" (ResetAsync los limpia).</summary>
public static class TestFiles
{
    /// <summary>Carpeta temporal para los archivos que guardan los tests (una por proceso de tests).</summary>
    public static readonly string Root = Path.Combine(Path.GetTempPath(), "fls-test-uploads");

    public static IFileStore Store() => new LocalFileStore(Root);

    /// <summary>Una fila de la plantilla de FL: N° de reserva, unidad, estado, entrada, salida, moneda, total.</summary>
    public sealed record Row(string Id, string Unit, string Status, string CheckIn, string CheckOut, string Currency = "ARS", string Total = "300000");

    /// <summary>CSV con los encabezados de la plantilla de FL (punto y coma, como lo guarda Excel en español).</summary>
    public static byte[] TemplateCsv(params Row[] rows)
    {
        var headers = FlTemplate.Columns.Select(c => c.Header).ToList();
        var builder = new StringBuilder();
        builder.AppendLine(string.Join(';', headers));
        foreach (var row in rows)
        {
            var values = new string[headers.Count];
            values[0] = row.Id;
            values[1] = row.Unit;
            values[2] = row.Status;
            values[3] = row.CheckIn;
            values[4] = row.CheckOut;
            values[5] = row.Currency;
            values[6] = row.Total;
            builder.AppendLine(string.Join(';', values.Select(v => v ?? "")));
        }

        return Encoding.UTF8.GetBytes(builder.ToString());
    }

    /// <summary>Encabezados de un formato "propio" que el sistema no conoce: hay que mapearlo.</summary>
    public static readonly string[] CustomHeaders =
        ["Código de reserva", "Unidad", "Estado", "Check in", "Check out", "Moneda", "Total", "Email del huésped"];

    public static byte[] CustomCsv(params Row[] rows)
    {
        var builder = new StringBuilder();
        builder.AppendLine(string.Join(';', CustomHeaders));
        foreach (var row in rows)
            builder.AppendLine(string.Join(';', row.Id, row.Unit, row.Status, row.CheckIn, row.CheckOut, row.Currency, row.Total, "persona@ejemplo.invalid"));
        return Encoding.UTF8.GetBytes(builder.ToString());
    }

    /// <summary>Mapeo válido para <see cref="CustomCsv"/>.</summary>
    public static MappingDefinition CustomMapping() => new()
    {
        Columns = new Dictionary<string, string>
        {
            [CanonicalFields.ReservationId] = "Código de reserva",
            [CanonicalFields.Unit] = "Unidad",
            [CanonicalFields.Status] = "Estado",
            [CanonicalFields.CheckIn] = "Check in",
            [CanonicalFields.CheckOut] = "Check out",
            [CanonicalFields.Currency] = "Moneda",
            [CanonicalFields.Total] = "Total",
        },
        DateFormat = MappingDefinition.DateDmy,
        DecimalSeparator = ",",
        DefaultSourceSystem = "airbnb",
    };

    /// <summary>Propiedad y unidad "TEST" en un cliente (como dueño de la base). Devuelve los ids.</summary>
    public static async Task<(int PropertyId, int UnitId)> CreateTestUnitAsync(int tenantId, string propertyName, string unitName, string currency = "ARS")
    {
        var propertyId = await TestDb.OwnerScalarAsync<int>(
            "INSERT INTO ops.property (tenant_id, name, currency) OUTPUT inserted.property_id VALUES (@tenantId, @propertyName, @currency);",
            new { tenantId, propertyName, currency });
        var unitId = await TestDb.OwnerScalarAsync<int>(
            "INSERT INTO ops.unit (tenant_id, property_id, name) OUTPUT inserted.unit_id VALUES (@tenantId, @propertyId, @unitName);",
            new { tenantId, propertyId, unitName });
        return (propertyId, unitId);
    }
}
