using System.Text;
using ClosedXML.Excel;
using FLSolutions.Core.Imports;

namespace FLSolutions.Tests.Unit;

internal static class Files
{
    public static TabularFile Csv(string text, Encoding? encoding = null)
    {
        var result = TabularReader.Read(new MemoryStream((encoding ?? new UTF8Encoding(false)).GetBytes(text)), "reservas.csv");
        Assert.True(result.Ok, result.Error);
        return result.Value!;
    }

    public static TabularFile Table(string[] headers, params string?[][] rows)
        => new(headers, rows.Select((r, i) => new TabularRow(i + 2, r.Select(v => v is null ? Cell.Empty : new Cell(v)).ToList())).ToList());

    public static readonly ConversionCatalogs Catalogs = ConversionCatalogs.Create(
        [("AR", "Argentina"), ("BR", "Brasil"), ("US", "Estados Unidos")],
        [new AgeBand("0-17", 0, 17), new AgeBand("18-24", 18, 24), new AgeBand("25-34", 25, 34), new AgeBand("35-44", 35, 44), new AgeBand("65+", 65, null)]);

    public static readonly string[] Sources = ["airbnb", "booking", "arion", "opera", "spreadsheet", "other"];
}

public class TabularReaderTests
{
    [Fact]
    public void Un_CSV_con_punto_y_coma_se_lee_con_sus_numeros_de_fila()
    {
        var file = Files.Csv("Reserva;Unidad;Total\nA-1;Cabaña 1;1.500,50\n\nA-2;Cabaña 2;900\n");

        Assert.Equal(["Reserva", "Unidad", "Total"], file.Headers);
        Assert.Equal(2, file.Rows.Count);
        Assert.Equal(2, file.Rows[0].RowNumber);
        Assert.Equal(4, file.Rows[1].RowNumber); // la fila 3 está vacía y se saltea, pero la numeración es la del archivo
        Assert.Equal("Cabaña 2", file.Rows[1].Cells[1].Text);
    }

    [Fact]
    public void Un_CSV_guardado_por_Excel_en_Windows_1252_conserva_las_tildes()
    {
        Encoding.RegisterProvider(CodePagesEncodingProvider.Instance);
        var file = Files.Csv("Código,Unidad\nA-1,Cabaña Ñandú\n", Encoding.GetEncoding(1252));

        Assert.Equal("Código", file.Headers[0]);
        Assert.Equal("Cabaña Ñandú", file.Rows[0].Cells[1].Text);
    }

    [Fact]
    public void Un_titulo_arriba_de_los_encabezados_se_ignora_y_los_encabezados_repetidos_se_distinguen()
    {
        var file = Files.Csv("Reporte de reservas\nReserva,Total,Total,\nA-1,10,20,\n");

        Assert.Equal(["Reserva", "Total", "Total (2)"], file.Headers);
        Assert.Equal(3, file.Rows[0].RowNumber);
    }

    [Fact]
    public void Un_XLSX_entrega_las_fechas_y_los_numeros_ya_tipados()
    {
        using var workbook = new XLWorkbook();
        var sheet = workbook.Worksheets.Add("Hoja1");
        sheet.Cell(1, 1).Value = "Reserva";
        sheet.Cell(1, 2).Value = "Check-in";
        sheet.Cell(1, 3).Value = "Total";
        sheet.Cell(2, 1).Value = 12345;
        sheet.Cell(2, 2).Value = new DateTime(2027, 1, 15);
        sheet.Cell(2, 3).Value = 1500.5;
        using var stream = new MemoryStream();
        workbook.SaveAs(stream);
        stream.Position = 0;

        var result = TabularReader.Read(stream, "reservas.xlsx");

        Assert.True(result.Ok, result.Error);
        var row = result.Value!.Rows.Single();
        Assert.Equal(2, row.RowNumber);
        Assert.Equal(12345m, row.Cells[0].Number);
        Assert.Equal(new DateTime(2027, 1, 15), row.Cells[1].Date);
        Assert.Equal(1500.5m, row.Cells[2].Number);
    }

    [Theory]
    [InlineData("reservas.xls", ".xlsx")]
    [InlineData("reservas.pdf", "Solo aceptamos")]
    [InlineData("reservas.xlsx", "No pudimos leer")] // dice ser Excel pero no lo es
    public void Un_archivo_que_no_se_puede_leer_se_rechaza_diciendo_que_hacer(string name, string expected)
    {
        var result = TabularReader.Read(new MemoryStream("esto no es un excel"u8.ToArray()), name);

        Assert.False(result.Ok);
        Assert.Contains(expected, result.Error);
    }

    [Theory]
    [InlineData("")]
    [InlineData("Reserva,Unidad,Total\n")]
    public void Un_archivo_sin_reservas_se_rechaza(string text)
    {
        var result = TabularReader.Read(new MemoryStream(Encoding.UTF8.GetBytes(text)), "vacio.csv");
        Assert.False(result.Ok);
    }
}

public class FlTemplateTests
{
    [Fact]
    public void La_plantilla_descargada_se_reconoce_sola_y_su_fila_de_ejemplo_se_convierte_sin_errores()
    {
        var result = TabularReader.Read(new MemoryStream(FlTemplate.BuildWorkbook()), FlTemplate.FileName);
        Assert.True(result.Ok, result.Error);
        var file = result.Value!;

        Assert.True(FlTemplate.Matches(file));
        Assert.Empty(MappingValidator.Validate(FlTemplate.Mapping(), file, Files.Sources));

        var converted = RowConverter.Convert(file, FlTemplate.Mapping(), Files.Catalogs);
        Assert.Empty(converted.Errors);
        var row = Assert.Single(converted.Rows);
        Assert.Equal("HM3X9K2PQ", row.SourceReservationId);
        Assert.Equal("Cabaña 1", row.SourceUnitRef);
        Assert.Equal("confirmed", row.StatusCode);
        Assert.Equal(new DateOnly(2027, 1, 15), row.CheckIn);
        Assert.Equal(new DateOnly(2027, 1, 18), row.CheckOut);
        Assert.Equal("ARS", row.Currency);
        Assert.Equal(300000m, row.TotalAmount);
        Assert.Equal("airbnb", row.SourceSystemCode);
        Assert.Equal("AR", row.GuestCountryCode);
        Assert.Equal("35-44", row.AgeBandCode);
        Assert.Equal(45000m, row.CommissionAmount);
        Assert.False(row.NightlyRateProvided);
    }

    [Fact]
    public void La_plantilla_no_tiene_columnas_de_datos_personales()
        => Assert.DoesNotContain(FlTemplate.Columns, c => PersonalData.IsPersonal(c.Header));

    [Fact]
    public void Un_archivo_con_otros_encabezados_no_se_confunde_con_la_plantilla()
        => Assert.False(FlTemplate.Matches(Files.Table(["N° de reserva", "Unidad", "Estado"], ["A", "B", "C"])));
}

public class MappingSuggesterTests
{
    private static readonly TabularFile AirbnbLike = Files.Table(
        ["Código de confirmación", "Estado", "Nombre del huésped", "Contacto", "Fecha de inicio", "Fecha de finalización", "Reservada", "Anuncio", "Ingresos", "Teléfono"],
        ["HMAAA", "Confirmada", "Juan Pérez", "+54 9 11 5555", "01/25/2027", "01/28/2027", "12/20/2026", "Cabaña frente al lago con vista", "$1,250.50", "555"],
        ["HMBBB", "Cancelada por el huésped", "Ana Gómez", "+54 9 11 4444", "02/02/2027", "02/05/2027", "01/10/2027", "Cabaña del bosque con parrilla", "$900.00", "444"],
        ["HMCCC", "Pendiente de pago", "Luis", "x", "02/10/2027", "02/12/2027", "01/15/2027", "Cabaña frente al lago con vista", "$500.00", "333"]);

    [Fact]
    public void Sugiere_las_columnas_por_su_nombre_y_deja_afuera_los_datos_personales()
    {
        var mapping = MappingSuggester.Suggest(AirbnbLike, "USD", "airbnb");

        Assert.Equal("Código de confirmación", mapping.ColumnFor(CanonicalFields.ReservationId));
        Assert.Equal("Anuncio", mapping.ColumnFor(CanonicalFields.Unit));
        Assert.Equal("Estado", mapping.ColumnFor(CanonicalFields.Status));
        Assert.Equal("Fecha de inicio", mapping.ColumnFor(CanonicalFields.CheckIn));
        Assert.Equal("Fecha de finalización", mapping.ColumnFor(CanonicalFields.CheckOut));
        Assert.Equal("Reservada", mapping.ColumnFor(CanonicalFields.BookedAt));
        Assert.Equal("Ingresos", mapping.ColumnFor(CanonicalFields.Total));
        Assert.DoesNotContain("Nombre del huésped", mapping.Columns.Values);
        Assert.DoesNotContain("Contacto", mapping.Columns.Values);
        Assert.DoesNotContain("Teléfono", mapping.Columns.Values);
    }

    [Fact]
    public void Detecta_fechas_mes_dia_montos_con_punto_decimal_y_los_estados_que_conoce()
    {
        var mapping = MappingSuggester.Suggest(AirbnbLike, "USD", "airbnb");

        Assert.Equal(MappingDefinition.DateMdy, mapping.DateFormat);
        Assert.Equal(".", mapping.DecimalSeparator);
        Assert.Equal("confirmed", mapping.StatusMap["Confirmada"]);
        Assert.Equal("cancelled", mapping.StatusMap["Cancelada por el huésped"]);
        Assert.False(mapping.StatusMap.ContainsKey("Pendiente de pago")); // no lo conoce: lo decide el administrador
    }

    [Fact]
    public void Una_palabra_suelta_dentro_de_otro_encabezado_no_alcanza_para_sugerir()
    {
        var mapping = MappingSuggester.Suggest(Files.Table(["Fecha reserva", "Depto"], ["01/02/2027", "A"]), "ARS");

        Assert.Null(mapping.ColumnFor(CanonicalFields.ReservationId));
        Assert.Null(mapping.ColumnFor(CanonicalFields.Unit));
    }

    [Fact]
    public void El_mapeo_sobrevive_guardarse_y_leerse_como_JSON()
    {
        var mapping = MappingSuggester.Suggest(AirbnbLike, "USD", "airbnb");
        mapping.StatusMap["Pendiente de pago"] = "confirmed";

        var restored = MappingDefinition.FromJson(mapping.ToJson());

        Assert.Equal(mapping.Columns, restored.Columns);
        Assert.Equal("confirmed", restored.StatusMap["PENDIENTE DE PAGO"]); // sin importar mayúsculas
        Assert.Equal(mapping.HeaderSignature, restored.HeaderSignature);
        Assert.Equal("airbnb", restored.DefaultSourceSystem);
    }

    [Fact]
    public void Los_mismos_encabezados_en_otro_orden_dan_la_misma_huella()
        => Assert.Equal(
            TextNormalizer.HeaderSignature(["Código", "Check-in", "TOTAL "]),
            TextNormalizer.HeaderSignature(["total", "codigo", "Check in"]));
}

public class MappingValidatorTests
{
    private static readonly TabularFile File = Files.Table(
        ["Reserva", "Unidad", "Estado", "Entrada", "Salida", "Total", "Nombre del huésped"],
        ["A-1", "Cabaña 1", "Confirmada", "01/02/2027", "03/02/2027", "100", "Juan"]);

    private static MappingDefinition Valid() => new()
    {
        Columns = new()
        {
            [CanonicalFields.ReservationId] = "Reserva", [CanonicalFields.Unit] = "Unidad", [CanonicalFields.Status] = "Estado",
            [CanonicalFields.CheckIn] = "Entrada", [CanonicalFields.CheckOut] = "Salida", [CanonicalFields.Total] = "Total",
        },
        DefaultCurrency = "ARS",
        DefaultSourceSystem = "airbnb",
    };

    [Fact]
    public void Un_mapeo_completo_no_tiene_problemas()
        => Assert.Empty(MappingValidator.Validate(Valid(), File, Files.Sources));

    [Fact]
    public void Sin_columna_de_numero_de_reserva_el_mapeo_se_rechaza_con_un_mensaje_claro()
    {
        var mapping = Valid();
        mapping.Columns.Remove(CanonicalFields.ReservationId);

        Assert.Contains(MappingValidator.MissingSourceIdMessage, MappingValidator.Validate(mapping, File, Files.Sources));
    }

    [Fact]
    public void Una_columna_con_datos_personales_no_se_puede_asignar_a_ningun_dato()
    {
        var mapping = Valid();
        mapping.Columns[CanonicalFields.GuestCity] = "Nombre del huésped";

        Assert.Contains(MappingValidator.Validate(mapping, File, Files.Sources), e => e.Contains("datos personales"));
    }

    [Fact]
    public void Sin_moneda_ni_montos_ni_canal_valido_el_mapeo_se_rechaza()
    {
        var mapping = Valid();
        mapping.DefaultCurrency = null;
        mapping.Columns.Remove(CanonicalFields.Total);
        mapping.DefaultSourceSystem = "inventado";
        mapping.StatusMap["x"] = "inexistente";

        var errors = MappingValidator.Validate(mapping, File, Files.Sources);

        Assert.Contains(errors, e => e.Contains("moneda"));
        Assert.Contains(errors, e => e.Contains("montos"));
        Assert.Contains(errors, e => e.Contains("canal"));
        Assert.Contains(errors, e => e.Contains("estado"));
    }

    [Fact]
    public void Una_columna_que_no_esta_en_el_archivo_o_usada_dos_veces_se_informa()
    {
        var mapping = Valid();
        mapping.Columns[CanonicalFields.Lodging] = "Total";
        mapping.Columns[CanonicalFields.Tax] = "No existe";

        var errors = MappingValidator.Validate(mapping, File, Files.Sources);

        Assert.Contains(errors, e => e.Contains("más de un dato"));
        Assert.Contains(errors, e => e.Contains("no está en el archivo"));
    }
}

public class PersonalDataTests
{
    [Theory]
    [InlineData("Nombre del huésped")]
    [InlineData("Guest name")]
    [InlineData("Huésped")]
    [InlineData("Email")]
    [InlineData("Correo electrónico")]
    [InlineData("Teléfono")]
    [InlineData("DNI")]
    [InlineData("N° de documento")]
    [InlineData("Apellido")]
    [InlineData("Fecha de nacimiento")]
    [InlineData("Datos del pasajero")]
    public void Reconoce_columnas_que_identifican_a_una_persona(string header)
        => Assert.True(PersonalData.IsPersonal(header));

    [Theory]
    [InlineData("País del huésped")]
    [InlineData("Nombre del anuncio")]
    [InlineData("Unidad")]
    [InlineData("Ciudad de origen")]
    [InlineData("Hotel")]
    [InlineData("Adultos")]
    [InlineData("Estado")]
    public void No_marca_columnas_que_no_identifican_a_nadie(string header)
        => Assert.False(PersonalData.IsPersonal(header));
}

public class RowConverterTests
{
    private static readonly string[] Headers =
        ["Reserva", "Unidad", "Estado", "Entrada", "Salida", "Moneda", "Total", "Canal", "Reservada", "Adultos", "País", "Edad", "Comisión", "Nombre del huésped"];

    private static MappingDefinition Mapping(Action<MappingDefinition>? change = null)
    {
        var mapping = new MappingDefinition
        {
            Columns = new()
            {
                [CanonicalFields.ReservationId] = "Reserva", [CanonicalFields.Unit] = "Unidad", [CanonicalFields.Status] = "Estado",
                [CanonicalFields.CheckIn] = "Entrada", [CanonicalFields.CheckOut] = "Salida", [CanonicalFields.Currency] = "Moneda",
                [CanonicalFields.Total] = "Total", [CanonicalFields.Channel] = "Canal", [CanonicalFields.BookedAt] = "Reservada",
                [CanonicalFields.Adults] = "Adultos", [CanonicalFields.GuestCountry] = "País", [CanonicalFields.AgeBand] = "Edad",
                [CanonicalFields.Commission] = "Comisión",
            },
            DateFormat = MappingDefinition.DateDmy,
            DecimalSeparator = ",",
            DefaultCurrency = "ARS",
            DefaultSourceSystem = "spreadsheet",
            StatusMap = new(StringComparer.OrdinalIgnoreCase) { ["Pendiente de pago"] = "confirmed" },
        };
        change?.Invoke(mapping);
        return mapping;
    }

    private static string?[] Row(string id = "A-1", string? unit = "Cabaña 1", string? status = "Confirmada", string? checkIn = "15/01/2027",
        string? checkOut = "18/01/2027", string? currency = "USD", string? total = "1.250,50", string? channel = "Booking.com",
        string? booked = "02/12/2026 14:30", string? adults = "2", string? country = "Brasil", string? age = "37", string? commission = "187,58",
        string? guest = "Juan Pérez")
        => [id, unit, status, checkIn, checkOut, currency, total, channel, booked, adults, country, age, commission, guest];

    [Fact]
    public void Una_fila_completa_se_convierte_a_los_datos_canonicos()
    {
        var result = RowConverter.Convert(Files.Table(Headers, Row()), Mapping(), Files.Catalogs);

        Assert.Empty(result.Errors);
        var row = Assert.Single(result.Rows);
        Assert.Equal(2, row.SourceRowNumber);
        Assert.Equal("A-1", row.SourceReservationId);
        Assert.Equal("confirmed", row.StatusCode);
        Assert.Equal("Confirmada", row.SourceStatusRaw);
        Assert.Equal(new DateOnly(2027, 1, 15), row.CheckIn);
        Assert.Equal(new DateOnly(2027, 1, 18), row.CheckOut);
        Assert.Equal(new DateTime(2026, 12, 2, 14, 30, 0), row.BookedAtSource);
        Assert.Equal("USD", row.Currency);
        Assert.Equal(1250.50m, row.TotalAmount);
        Assert.Equal(187.58m, row.CommissionAmount);
        Assert.Equal("booking", row.SourceSystemCode);
        Assert.Equal((byte)2, row.Adults);
        Assert.Equal("BR", row.GuestCountryCode);
        Assert.Equal("35-44", row.AgeBandCode); // llega la edad exacta, se guarda solo el rango
        Assert.Equal(32, row.RowHash.Length);
    }

    [Fact]
    public void El_nombre_del_huesped_no_llega_a_ningun_campo_de_la_fila()
    {
        var row = RowConverter.Convert(Files.Table(Headers, Row(guest: "Juan Pérez Zzyzx")), Mapping(), Files.Catalogs).Rows.Single();

        var everything = string.Join("|", typeof(StagingRow).GetProperties().Select(p => p.GetValue(row)?.ToString()));
        Assert.DoesNotContain("Zzyzx", everything);
    }

    [Fact]
    public void Una_fecha_o_un_monto_que_no_se_entiende_queda_como_error_de_esa_fila_sin_el_valor()
    {
        var result = RowConverter.Convert(
            Files.Table(Headers, Row(), Row(id: "A-2", checkIn: "31/02/2027", total: "mil pesos")), Mapping(), Files.Catalogs);

        Assert.Equal(2, result.Rows.Count);
        Assert.Null(result.Rows[1].CheckIn);
        Assert.Null(result.Rows[1].TotalAmount);
        Assert.Equal(
            [new ParseError(3, CanonicalFields.CheckIn, ParseError.InvalidDate), new ParseError(3, CanonicalFields.Total, ParseError.InvalidAmount)],
            result.Errors);
    }

    [Theory]
    [InlineData("dmy", "05/03/2027", 2027, 3, 5)]
    [InlineData("mdy", "05/03/2027", 2027, 5, 3)]
    [InlineData("dmy", "2027-03-05", 2027, 3, 5)] // el formato ISO se acepta siempre
    [InlineData("mdy", "3/5/27", 2027, 3, 5)]
    [InlineData("ymd", "2027/3/5", 2027, 3, 5)]
    public void Las_fechas_se_leen_segun_el_formato_del_mapeo(string format, string text, int year, int month, int day)
        => Assert.Equal(new DateTime(year, month, day), RowConverter.ParseDateTime(new Cell(text), format));

    [Theory]
    [InlineData("dmy", "13/13/2027")]
    [InlineData("ymd", "05/03/2027")]
    [InlineData("dmy", "05/03/1927")]
    [InlineData("dmy", "mañana")]
    public void Una_fecha_imposible_o_en_otro_formato_no_se_adivina(string format, string text)
        => Assert.Null(RowConverter.ParseDateTime(new Cell(text), format));

    [Theory]
    [InlineData(",", "1.250,50", 1250.50)]
    [InlineData(".", "1,250.50", 1250.50)]
    [InlineData(",", "$ 1.500", 1500)]       // con coma decimal, el punto de "1.500" es de miles
    [InlineData(".", "1.500", 1.5)]          // con punto decimal, es un decimal
    [InlineData(",", "270000.50", 270000.50)] // un solo separador sin tres dígitos detrás: es el decimal
    [InlineData(".", "99,5", 99.5)]
    [InlineData(",", "ARS 300000", 300000)]
    [InlineData(",", "-150,00", -150)]
    [InlineData(",", "1.234.567", 1234567)]
    public void Los_montos_se_leen_con_el_separador_del_mapeo(string separator, string text, double expected)
        => Assert.Equal((decimal)expected, RowConverter.ParseAmount(new Cell(text), separator));

    [Fact]
    public void Las_celdas_tipadas_de_Excel_no_dependen_del_formato_elegido()
    {
        Assert.Equal(new DateTime(2027, 3, 5), RowConverter.ParseDateTime(new Cell(null, Date: new DateTime(2027, 3, 5)), "mdy"));
        Assert.Equal(1500.5m, RowConverter.ParseAmount(new Cell(null, Number: 1500.5m), ","));
    }

    [Fact]
    public void Los_estados_usan_primero_la_traduccion_del_mapeo_despues_las_conocidas_y_si_no_quedan_sin_traducir()
    {
        var rows = RowConverter.Convert(Files.Table(Headers,
            Row(id: "1", status: "pendiente de pago"), Row(id: "2", status: "Cancelada por el huésped"), Row(id: "3", status: "En disputa")),
            Mapping(), Files.Catalogs).Rows;

        Assert.Equal(["confirmed", "cancelled", null], rows.Select(r => r.StatusCode));
        Assert.Equal("En disputa", rows[2].SourceStatusRaw);
    }

    [Fact]
    public void Sin_moneda_en_la_fila_se_usa_la_del_mapeo_y_una_moneda_rara_no_se_adivina()
    {
        var rows = RowConverter.Convert(Files.Table(Headers,
            Row(id: "1", currency: null), Row(id: "2", currency: "u$s"), Row(id: "3", currency: "Pesos argentinos"), Row(id: "4", currency: "$")),
            Mapping(), Files.Catalogs).Rows;

        Assert.Equal(["ARS", "USD", RowConverter.UnknownCurrency, "ARS"], rows.Select(r => r.Currency));
    }

    [Fact]
    public void Un_canal_desconocido_o_vacio_usa_el_canal_por_defecto_del_mapeo()
    {
        var rows = RowConverter.Convert(Files.Table(Headers,
            Row(id: "1", channel: "AIRBNB"), Row(id: "2", channel: null), Row(id: "3", channel: "Expedia"), Row(id: "4", channel: "Directo")),
            Mapping(m => m.DefaultSourceSystem = "other"), Files.Catalogs).Rows;

        Assert.Equal(["airbnb", "other", "other", "other"], rows.Select(r => r.SourceSystemCode));
    }

    [Fact]
    public void Los_datos_opcionales_del_huesped_que_no_se_reconocen_quedan_vacios_sin_rechazar_la_fila()
    {
        var result = RowConverter.Convert(Files.Table(Headers, Row(country: "Atlántida", age: "joven", adults: "dos")), Mapping(), Files.Catalogs);

        Assert.Empty(result.Errors);
        var row = result.Rows.Single();
        Assert.Null(row.GuestCountryCode);
        Assert.Null(row.AgeBandCode);
        Assert.Null(row.Adults);
    }

    [Fact]
    public void La_misma_fila_da_la_misma_huella_y_un_cambio_en_cualquier_dato_la_cambia()
    {
        byte[] Hash(string?[] row) => RowConverter.Convert(Files.Table(Headers, row), Mapping(), Files.Catalogs).Rows.Single().RowHash;

        Assert.Equal(Hash(Row()), Hash(Row()));
        Assert.Equal(Hash(Row()), Hash(Row(guest: "Otra persona"))); // el nombre no forma parte de la fila
        Assert.NotEqual(Hash(Row()), Hash(Row(status: "Cancelada")));
        Assert.NotEqual(Hash(Row()), Hash(Row(total: "1.250,51")));
    }

    [Fact]
    public void Una_fila_sin_nada_en_las_columnas_mapeadas_se_saltea()
    {
        var empty = new string?[Headers.Length];
        empty[^1] = "Total general"; // solo hay algo en una columna que no se importa

        var result = RowConverter.Convert(Files.Table(Headers, Row(), empty), Mapping(), Files.Catalogs);

        Assert.Single(result.Rows);
    }

    [Fact]
    public void Con_montos_por_noche_la_fila_lo_indica()
        => Assert.True(RowConverter.Convert(Files.Table(Headers, Row()), Mapping(m => m.AmountsPerNight = true), Files.Catalogs).Rows.Single().NightlyRateProvided);
}
