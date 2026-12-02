using System.Text;
using FLSolutions.Core.Files;

namespace FLSolutions.Tests.Unit;

public class FileStoreTests : IDisposable
{
    private readonly string _root = Path.Combine(Path.GetTempPath(), "fls-files-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_root)) Directory.Delete(_root, recursive: true);
    }

    [Theory]
    [InlineData("Reservas Enero.xlsx", "Reservas_Enero.xlsx")]
    [InlineData("..\\..\\windows\\system32.csv", "system32.csv")]
    [InlineData("../../etc/passwd.csv", "passwd.csv")]
    [InlineData("Cabaña ñandú (1).CSV", "Cabana_nandu_1.csv")]
    [InlineData("....csv", "archivo.csv")]
    [InlineData("sin extension", "sin_extension")]
    public void El_nombre_del_archivo_se_sanea(string original, string expected)
        => Assert.Equal(expected, UploadPaths.SafeFileName(original));

    [Fact]
    public void La_ruta_lleva_cliente_y_carga()
        => Assert.Equal("7/42/reservas.csv", UploadPaths.For(7, 42, "reservas.csv"));

    [Fact]
    public async Task Guarda_y_lee_el_mismo_contenido()
    {
        var store = new LocalFileStore(_root);
        await store.SaveAsync("7/42/reservas.csv", new MemoryStream(Encoding.UTF8.GetBytes("hola")));

        await using var stream = await store.OpenReadAsync("7/42/reservas.csv");
        Assert.NotNull(stream);
        using var reader = new StreamReader(stream!);
        Assert.Equal("hola", await reader.ReadToEndAsync());
        Assert.True(File.Exists(Path.Combine(_root, "7", "42", "reservas.csv")));
    }

    [Fact]
    public async Task Un_archivo_que_no_existe_devuelve_null()
        => Assert.Null(await new LocalFileStore(_root).OpenReadAsync("7/42/no-esta.csv"));

    [Theory]
    [InlineData("../afuera.csv")]
    [InlineData("7/../../afuera.csv")]
    [InlineData("7\\42\\x.csv")]
    [InlineData("/7/42/x.csv")]
    [InlineData("C:/x.csv")]
    public async Task Una_ruta_que_sale_de_la_raiz_se_rechaza(string path)
    {
        var store = new LocalFileStore(_root);
        await Assert.ThrowsAsync<ArgumentException>(() => store.SaveAsync(path, new MemoryStream([1])));
        await Assert.ThrowsAsync<ArgumentException>(() => store.OpenReadAsync(path));
    }
}
