using FLSolutions.Core.Config;
using FLSolutions.Core.Imports;
using FLSolutions.Portal.Infrastructure;
using Microsoft.AspNetCore.Mvc;

namespace FLSolutions.Portal.Pages.Cargas;

/// <summary>Lo que manda el formulario de mapeo.</summary>
public sealed class MappingForm
{
    public Dictionary<string, string?> Columns { get; set; } = new(StringComparer.Ordinal);
    public string DateFormat { get; set; } = MappingDefinition.DateDmy;
    public string DecimalSeparator { get; set; } = ",";
    public string? DefaultCurrency { get; set; }
    public string DefaultSource { get; set; } = "spreadsheet";
    public bool AmountsPerNight { get; set; }
    public List<string> StatusValues { get; set; } = [];
    public List<string?> StatusCodes { get; set; } = [];
    public List<string> ChannelValues { get; set; } = [];
    public List<string?> ChannelCodes { get; set; } = [];

    /// <summary>"new" = guardar como formato nuevo; "existing" = versión nueva de <see cref="ExistingMappingId"/>.</summary>
    public string SaveMode { get; set; } = "new";
    public string? NewName { get; set; }
    public int? ExistingMappingId { get; set; }

    public static MappingForm From(MappingDefinition mapping, MappingEditor editor) => new()
    {
        Columns = CanonicalFields.All.ToDictionary(f => f.Key, f => mapping.ColumnFor(f.Key), StringComparer.Ordinal),
        DateFormat = mapping.DateFormat,
        DecimalSeparator = mapping.DecimalSeparator,
        DefaultCurrency = mapping.DefaultCurrency,
        DefaultSource = mapping.DefaultSourceSystem,
        AmountsPerNight = mapping.AmountsPerNight,
        StatusValues = editor.StatusValues.ToList(),
        StatusCodes = editor.StatusValues.Select(v => mapping.StatusMap.GetValueOrDefault(v) ?? KnownValues.Status(v)).ToList(),
        ChannelValues = editor.ChannelValues.ToList(),
        ChannelCodes = editor.ChannelValues.Select(v => mapping.ChannelMap.GetValueOrDefault(v) ?? KnownValues.Channel(v)).ToList(),
        SaveMode = editor.CurrentMappingId is null ? "new" : "existing",
        ExistingMappingId = editor.CurrentMappingId,
    };

    public MappingDefinition ToMapping()
    {
        var mapping = new MappingDefinition
        {
            DateFormat = DateFormat,
            DecimalSeparator = DecimalSeparator,
            DefaultCurrency = string.IsNullOrWhiteSpace(DefaultCurrency) ? null : DefaultCurrency,
            DefaultSourceSystem = DefaultSource,
            AmountsPerNight = AmountsPerNight,
        };
        foreach (var (field, header) in Columns)
            if (!string.IsNullOrWhiteSpace(header)) mapping.Columns[field] = header;
        for (var i = 0; i < StatusValues.Count && i < StatusCodes.Count; i++)
            if (!string.IsNullOrWhiteSpace(StatusCodes[i])) mapping.StatusMap[StatusValues[i]] = StatusCodes[i]!;
        for (var i = 0; i < ChannelValues.Count && i < ChannelCodes.Count; i++)
            if (!string.IsNullOrWhiteSpace(ChannelCodes[i])) mapping.ChannelMap[ChannelValues[i]] = ChannelCodes[i]!;
        return mapping;
    }
}

public class MapeoModel(RequestContext ctx, IUploadService uploads, IMappingService mappings) : PortalPage(ctx)
{
    [BindProperty(SupportsGet = true)]
    public int Id { get; set; }

    [BindProperty]
    public MappingForm Form { get; set; } = new();

    public UploadDetail Upload { get; private set; } = null!;
    public MappingEditor Editor { get; private set; } = null!;
    public IReadOnlyList<(string Code, string Name)> Sources { get; private set; } = [];
    public MappingPreview? Preview { get; private set; }
    public string? Problem { get; private set; }

    public IEnumerable<string> ImportableHeaders => Editor.File.Headers.Where(h => !Editor.PersonalColumns.Contains(h));

    /// <summary>Carga la carga, el archivo y la propuesta. Devuelve un resultado si no se puede seguir.</summary>
    private async Task<IActionResult?> LoadAsync(CancellationToken ct)
    {
        var upload = await uploads.GetAsync(Scope, Id, ct);
        if (upload is null) return NotFound();
        if (!UploadStatus.IsBeforeProcessing(upload.StatusCode)) return RedirectToPage("Detalle", new { id = Id });

        var file = await uploads.ReadFileAsync(Scope, upload, ct);
        if (!file.Ok)
        {
            TempData[ErrorKey] = file.Error;
            return RedirectToPage("Detalle", new { id = Id });
        }

        var editor = await mappings.GetEditorAsync(Scope, upload, file.Value!, ct);
        if (!editor.Ok)
        {
            TempData[ErrorKey] = editor.Error;
            return RedirectToPage("Detalle", new { id = Id });
        }

        Upload = upload;
        Editor = editor.Value!;
        Sources = await mappings.ListSourceSystemsAsync(ct);
        return null;
    }

    public async Task<IActionResult> OnGetAsync(CancellationToken ct)
    {
        if (await LoadAsync(ct) is { } stop) return stop;
        Form = MappingForm.From(Editor.Suggested, Editor);
        Preview = await mappings.PreviewAsync(Editor.File, Editor.Suggested, ct);
        return Page();
    }

    /// <summary>Recalcula la vista previa con lo elegido, sin guardar nada.</summary>
    public async Task<IActionResult> OnPostPreviewAsync(CancellationToken ct)
    {
        if (await LoadAsync(ct) is { } stop) return stop;
        var mapping = Form.ToMapping();
        Preview = await mappings.PreviewAsync(Editor.File, mapping, ct);
        AddTranslationRows(mapping);
        return Page();
    }

    public async Task<IActionResult> OnPostSaveAsync(CancellationToken ct)
    {
        if (await LoadAsync(ct) is { } stop) return stop;
        var mapping = Form.ToMapping();
        var input = Form.SaveMode == "existing"
            ? new MappingSaveInput(Form.ExistingMappingId, null, mapping)
            : new MappingSaveInput(null, Form.NewName, mapping);

        var result = await mappings.SaveAsync(Scope, Id, Editor.File, input, ct);
        if (result.Ok)
        {
            TempData[OkKey] = "Formato guardado. Las próximas cargas con estas columnas se reconocen solas.";
            return RedirectToPage("Confirmar", new { id = Id });
        }

        Problem = result.Error;
        Preview = await mappings.PreviewAsync(Editor.File, mapping, ct);
        AddTranslationRows(mapping);
        return Page();
    }

    /// <summary>Si cambiaron las columnas de estado o canal, se ofrecen los valores de la columna nueva para traducir.</summary>
    private void AddTranslationRows(MappingDefinition mapping)
    {
        void Refresh(string field, List<string> values, List<string?> codes, Func<string, string?> known)
        {
            var column = mapping.ColumnFor(field);
            var distinct = column is null ? [] : Editor.File.DistinctValues(column);
            if (distinct.SequenceEqual(values)) return;
            var previous = values.Zip(codes).ToDictionary(p => p.First, p => p.Second, StringComparer.OrdinalIgnoreCase);
            values.Clear();
            codes.Clear();
            foreach (var value in distinct)
            {
                values.Add(value);
                codes.Add(previous.GetValueOrDefault(value) ?? known(value));
            }
        }

        Refresh(CanonicalFields.Status, Form.StatusValues, Form.StatusCodes, KnownValues.Status);
        Refresh(CanonicalFields.Channel, Form.ChannelValues, Form.ChannelCodes, KnownValues.Channel);
    }

    public static IReadOnlyList<Option> Currencies => ConfigCatalog.Currencies;
}
