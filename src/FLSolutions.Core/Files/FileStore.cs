using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Options;

namespace FLSolutions.Core.Files;

/// <summary>
/// Dónde quedan los archivos que suben los clientes. En dev es una carpeta local; en prod, un contenedor privado de
/// Blob Storage con la misma interfaz. Las rutas son siempre <c>{tenant_id}/{upload_id}/{archivo}</c> y se arman solo en
/// el servidor (<see cref="UploadPaths"/>).
/// </summary>
public interface IFileStore
{
    Task SaveAsync(string path, Stream content, CancellationToken ct = default);

    /// <summary>Abre el archivo para leer, o <c>null</c> si no existe.</summary>
    Task<Stream?> OpenReadAsync(string path, CancellationToken ct = default);
}

public sealed class FileStoreOptions
{
    public const string SectionName = "Files";

    /// <summary>
    /// Carpeta raíz de la versión local. Admite variables de entorno (<c>%LOCALAPPDATA%</c>); relativa = relativa al
    /// directorio de la aplicación. Tiene que quedar fuera del repositorio.
    /// </summary>
    public string Root { get; set; } = "%LOCALAPPDATA%/FLSolutions/uploads";
}

/// <summary>Rutas de los archivos de una carga. Nunca usan texto del cliente sin sanear.</summary>
public static partial class UploadPaths
{
    public static string For(int tenantId, int uploadId, string originalFileName)
        => $"{tenantId}/{uploadId}/{SafeFileName(originalFileName)}";

    /// <summary>Solo letras, números, guion, guion bajo y punto; sin rutas; con la extensión original en minúsculas.</summary>
    public static string SafeFileName(string originalFileName)
    {
        var name = Path.GetFileName(originalFileName.Replace('\\', '/'));
        var extension = Path.GetExtension(name).ToLowerInvariant();
        var stem = Path.GetFileNameWithoutExtension(name).Normalize(NormalizationForm.FormD);

        var builder = new StringBuilder(stem.Length);
        foreach (var ch in stem)
        {
            if (char.IsAsciiLetterOrDigit(ch) || ch is '-' or '_') builder.Append(ch);
            else if (ch is ' ' or '.') builder.Append('_');
        }

        var safeStem = builder.ToString().Trim('_');
        if (safeStem.Length == 0) safeStem = "archivo";
        if (safeStem.Length > 80) safeStem = safeStem[..80];
        if (!SafeExtension().IsMatch(extension)) extension = "";
        return safeStem + extension;
    }

    [GeneratedRegex(@"^\.[a-z0-9]{1,10}$")]
    private static partial Regex SafeExtension();
}

/// <summary>Versión de dev: guarda en una carpeta local, fuera del repositorio.</summary>
public sealed partial class LocalFileStore : IFileStore
{
    private readonly string _root;

    public LocalFileStore(IOptions<FileStoreOptions> options)
        : this(options.Value.Root)
    {
    }

    public LocalFileStore(string root)
    {
        root = Environment.ExpandEnvironmentVariables(root);
        _root = Path.GetFullPath(Path.IsPathRooted(root) ? root : Path.Combine(AppContext.BaseDirectory, root));
    }

    public async Task SaveAsync(string path, Stream content, CancellationToken ct = default)
    {
        var fullPath = Resolve(path);
        Directory.CreateDirectory(Path.GetDirectoryName(fullPath)!);
        await using var file = new FileStream(fullPath, FileMode.Create, FileAccess.Write, FileShare.None);
        await content.CopyToAsync(file, ct);
    }

    public Task<Stream?> OpenReadAsync(string path, CancellationToken ct = default)
    {
        var fullPath = Resolve(path);
        Stream? stream = File.Exists(fullPath) ? new FileStream(fullPath, FileMode.Open, FileAccess.Read, FileShare.Read) : null;
        return Task.FromResult(stream);
    }

    /// <summary>Ruta física dentro de la raíz. Rechaza cualquier ruta que intente salir de ella.</summary>
    private string Resolve(string path)
    {
        if (!ValidPath().IsMatch(path))
            throw new ArgumentException("Ruta de archivo inválida.", nameof(path));

        var fullPath = Path.GetFullPath(Path.Combine(_root, path));
        if (!fullPath.StartsWith(_root + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
            throw new ArgumentException("Ruta de archivo inválida.", nameof(path));
        return fullPath;
    }

    // tenant/upload/archivo, o seed/archivo para los datos sintéticos; sin "..", sin barras invertidas.
    [GeneratedRegex(@"^[A-Za-z0-9_-]+(/[A-Za-z0-9_-]+)*/[A-Za-z0-9_-]+(\.[a-z0-9]{1,10})?$")]
    private static partial Regex ValidPath();
}
