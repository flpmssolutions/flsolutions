using System.Data;
using System.Text;
using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Files;
using FLSolutions.Core.Imports;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Background;

/// <summary>
/// Lee el archivo de una carga confirmada y deja sus filas en <c>staging.reservation</c> (D3). Corre con la identidad
/// del job y el tenant de la carga fijado en la sesión. Repetible: borra lo que haya dejado un intento anterior.
/// </summary>
public static class StagingWriter
{
    /// <summary>Error de la carga que ve el cliente cuando no se pudo leer (código del catálogo).</summary>
    public sealed record Failure(string ErrorCode, string LogMessage);

    private const int RowsPerBatch = 80; // 22 parámetros por fila: queda por debajo del límite de 2100.

    private static readonly string[] Columns =
    [
        "source_row_number", "row_hash", "source_system_code", "source_reservation_id", "source_unit_ref", "source_status_raw",
        "status_code", "booked_at_source", "check_in", "check_out", "adults", "children", "guest_country_code", "guest_origin_city",
        "age_band_code", "currency", "total_amount", "lodging_amount", "discount_amount", "tax_amount", "commission_amount",
        "nightly_rate_provided",
    ];

    /// <summary>Devuelve <c>null</c> si salió bien, o el motivo por el que la carga tiene que quedar fallida.</summary>
    public static async Task<Failure?> WriteAsync(SqlConnection db, IFileStore files, int tenantId, int uploadId, CancellationToken ct)
    {
        var upload = await db.QuerySingleOrDefaultAsync<(string FileName, string BlobPath, int? MappingVersionId)>(new CommandDefinition(
            "SELECT file_name, blob_path, mapping_version_id FROM ops.upload_batch WHERE tenant_id = @tenantId AND upload_id = @uploadId;",
            new { tenantId, uploadId }, cancellationToken: ct));
        if (upload.BlobPath is null) return new Failure("processing_error", "La carga no existe.");
        if (upload.MappingVersionId is null) return new Failure("processing_error", "La carga confirmada no tiene versión de mapeo.");

        var json = await MappingStore.GetColumnMapAsync(db, null, upload.MappingVersionId.Value, ct);
        var mapping = json is null ? null : MappingStore.TryParse(json);
        if (mapping is null || mapping.ColumnFor(CanonicalFields.ReservationId) is null)
            return new Failure("processing_error", $"La versión de mapeo {upload.MappingVersionId} no se puede usar para leer archivos.");

        OpResult<TabularFile> parsed;
        await using (var stream = await files.OpenReadAsync(upload.BlobPath, ct))
        {
            if (stream is null) return new Failure("invalid_file", $"No se encontró el archivo '{upload.BlobPath}'.");
            using var buffer = new MemoryStream();
            await stream.CopyToAsync(buffer, ct);
            buffer.Position = 0;
            parsed = TabularReader.Read(buffer, upload.FileName);
        }

        if (!parsed.Ok) return new Failure("invalid_file", parsed.Error ?? "Archivo ilegible.");

        var catalogs = await ConversionCatalogLoader.LoadAsync(db, null, ct);
        var converted = RowConverter.Convert(parsed.Value!, mapping, catalogs);

        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        await db.ExecuteAsync(new CommandDefinition(
            """
            DELETE FROM staging.reservation WHERE tenant_id = @tenantId AND upload_id = @uploadId;
            DELETE FROM ops.upload_row_error WHERE tenant_id = @tenantId AND upload_id = @uploadId;
            """, new { tenantId, uploadId }, tx, cancellationToken: ct));

        foreach (var batch in converted.Rows.Chunk(RowsPerBatch))
            await InsertBatchAsync(db, tx, tenantId, uploadId, batch, ct);

        if (converted.Errors.Count > 0)
            await db.ExecuteAsync(new CommandDefinition(
                """
                INSERT INTO ops.upload_row_error (tenant_id, upload_id, source_row_number, column_name, error_code, message, suggested_action)
                SELECT @tenantId, @uploadId, @SourceRowNumber, @ColumnName, c.error_code, c.default_message, c.suggested_action
                FROM ops.upload_error_code AS c
                WHERE c.error_code = @ErrorCode;
                """,
                converted.Errors.Select(e => new { tenantId, uploadId, e.SourceRowNumber, e.ColumnName, e.ErrorCode }),
                tx, cancellationToken: ct));

        await tx.CommitAsync(ct);
        return null;
    }

    private static async Task InsertBatchAsync(SqlConnection db, SqlTransaction tx, int tenantId, int uploadId, StagingRow[] rows, CancellationToken ct)
    {
        await using var cmd = db.CreateCommand();
        cmd.Transaction = tx;
        cmd.Parameters.Add("@t", SqlDbType.Int).Value = tenantId;
        cmd.Parameters.Add("@u", SqlDbType.Int).Value = uploadId;

        var sql = new StringBuilder("INSERT INTO staging.reservation (tenant_id, upload_id, ")
            .Append(string.Join(", ", Columns)).Append(") VALUES ");

        for (var i = 0; i < rows.Length; i++)
        {
            var r = rows[i];
            if (i > 0) sql.Append(", ");
            sql.Append("(@t, @u");
            for (var c = 0; c < Columns.Length; c++) sql.Append(", @p").Append(i).Append('_').Append(c);
            sql.Append(')');

            void Add(int column, SqlDbType type, object? value, int size = 0, byte precision = 0, byte scale = 0)
            {
                var p = cmd.Parameters.Add($"@p{i}_{column}", type, size);
                if (precision > 0) { p.Precision = precision; p.Scale = scale; }
                p.Value = value ?? DBNull.Value;
            }

            Add(0, SqlDbType.Int, r.SourceRowNumber);
            Add(1, SqlDbType.Binary, r.RowHash, 32);
            Add(2, SqlDbType.VarChar, r.SourceSystemCode, 30);
            Add(3, SqlDbType.NVarChar, r.SourceReservationId, 100);
            Add(4, SqlDbType.NVarChar, r.SourceUnitRef, 200);
            Add(5, SqlDbType.NVarChar, r.SourceStatusRaw, 100);
            Add(6, SqlDbType.VarChar, r.StatusCode, 30);
            Add(7, SqlDbType.DateTime2, r.BookedAtSource);
            Add(8, SqlDbType.Date, r.CheckIn?.ToDateTime(TimeOnly.MinValue));
            Add(9, SqlDbType.Date, r.CheckOut?.ToDateTime(TimeOnly.MinValue));
            Add(10, SqlDbType.TinyInt, r.Adults);
            Add(11, SqlDbType.TinyInt, r.Children);
            Add(12, SqlDbType.Char, r.GuestCountryCode, 2);
            Add(13, SqlDbType.NVarChar, r.GuestOriginCity, 100);
            Add(14, SqlDbType.VarChar, r.AgeBandCode, 10);
            Add(15, SqlDbType.Char, r.Currency, 3);
            Add(16, SqlDbType.Decimal, r.TotalAmount, precision: 19, scale: 4);
            Add(17, SqlDbType.Decimal, r.LodgingAmount, precision: 19, scale: 4);
            Add(18, SqlDbType.Decimal, r.DiscountAmount, precision: 19, scale: 4);
            Add(19, SqlDbType.Decimal, r.TaxAmount, precision: 19, scale: 4);
            Add(20, SqlDbType.Decimal, r.CommissionAmount, precision: 19, scale: 4);
            Add(21, SqlDbType.Bit, r.NightlyRateProvided);
        }

        cmd.CommandText = sql.Append(';').ToString();
        await cmd.ExecuteNonQueryAsync(ct);
    }
}
