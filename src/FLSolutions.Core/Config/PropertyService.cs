using Dapper;
using FLSolutions.Core.Common;
using FLSolutions.Core.Data;
using FLSolutions.Core.Tenancy;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Config;

public sealed record PropertySummary(int PropertyId, string Name, string? City, string Currency, string StatusCode, int ActiveUnits, int TotalUnits)
{
    public bool IsActive => StatusCode == "active";
}

public sealed record PropertyDetail(
    int PropertyId, string Name, string? City, string CountryCode, string TimeZone, string Currency,
    bool ExcludeOwnerBlock, string StatusCode, bool HasReservations)
{
    public bool IsActive => StatusCode == "active";
}

public sealed record UnitRow(int UnitId, string Name, int? Capacity, string StatusCode)
{
    public bool IsActive => StatusCode == "active";
}

public sealed record ListingRow(int UnitSourceRefId, int UnitId, string SourceSystemCode, string SourceName, string SourceUnitRef);

public sealed record PropertyInput(string? Name, string? City, string? CountryCode, string? TimeZone, string? Currency, bool ExcludeOwnerBlock);

public sealed record UnitInput(string? Name, int? Capacity);

public sealed record UnitUsage(int ActiveUnits, int? Limit)
{
    public bool AtLimit => Limit is not null && ActiveUnits >= Limit;
}

public sealed record Option(string Code, string Name);

/// <summary>Listas cerradas que ofrecen los formularios. Lo que no está acá se rechaza.</summary>
public static class ConfigCatalog
{
    /// <summary>Zonas horarias (id de Windows, el que usa <c>AT TIME ZONE</c> en SQL Server).</summary>
    public static readonly IReadOnlyList<Option> TimeZones =
    [
        new("Argentina Standard Time", "Argentina (Buenos Aires)"),
        new("Montevideo Standard Time", "Uruguay (Montevideo)"),
        new("Pacific SA Standard Time", "Chile (Santiago)"),
        new("E. South America Standard Time", "Brasil (Brasilia)"),
        new("Paraguay Standard Time", "Paraguay (Asunción)"),
        new("SA Western Standard Time", "Bolivia (La Paz)"),
        new("SA Pacific Standard Time", "Perú, Colombia, Ecuador"),
        new("Central Standard Time (Mexico)", "México (Ciudad de México)"),
        new("Eastern Standard Time", "Estados Unidos (Este)"),
        new("Romance Standard Time", "España (Madrid)"),
        new("UTC", "UTC"),
    ];

    public static readonly IReadOnlyList<Option> Currencies =
    [
        new("ARS", "ARS · Peso argentino"),
        new("USD", "USD · Dólar estadounidense"),
        new("EUR", "EUR · Euro"),
        new("UYU", "UYU · Peso uruguayo"),
        new("CLP", "CLP · Peso chileno"),
        new("BRL", "BRL · Real"),
        new("PYG", "PYG · Guaraní"),
        new("BOB", "BOB · Boliviano"),
        new("PEN", "PEN · Sol"),
        new("COP", "COP · Peso colombiano"),
        new("MXN", "MXN · Peso mexicano"),
    ];

    public static bool IsTimeZone(string? code) => TimeZones.Any(o => o.Code == code);
    public static bool IsCurrency(string? code) => Currencies.Any(o => o.Code == code);
}

public interface IPropertyService
{
    Task<IReadOnlyList<PropertySummary>> ListAsync(TenantScope scope, CancellationToken ct = default);
    Task<PropertyDetail?> GetAsync(TenantScope scope, int propertyId, CancellationToken ct = default);
    Task<IReadOnlyList<UnitRow>> ListUnitsAsync(TenantScope scope, int propertyId, CancellationToken ct = default);
    Task<IReadOnlyList<ListingRow>> ListListingsAsync(TenantScope scope, int propertyId, CancellationToken ct = default);
    Task<IReadOnlyList<Option>> ListCountriesAsync(CancellationToken ct = default);
    Task<IReadOnlyList<Option>> ListSourceSystemsAsync(CancellationToken ct = default);
    Task<UnitUsage> GetUnitUsageAsync(TenantScope scope, CancellationToken ct = default);

    Task<OpResult<int>> CreateAsync(TenantScope scope, PropertyInput input, CancellationToken ct = default);
    Task<OpResult> UpdateAsync(TenantScope scope, int propertyId, PropertyInput input, CancellationToken ct = default);
    Task<OpResult> SetStatusAsync(TenantScope scope, int propertyId, bool active, CancellationToken ct = default);

    Task<OpResult<int>> AddUnitAsync(TenantScope scope, int propertyId, UnitInput input, CancellationToken ct = default);
    Task<OpResult> UpdateUnitAsync(TenantScope scope, int unitId, UnitInput input, CancellationToken ct = default);
    Task<OpResult> SetUnitStatusAsync(TenantScope scope, int unitId, bool active, CancellationToken ct = default);

    Task<OpResult> LinkListingAsync(TenantScope scope, int unitId, string? sourceSystemCode, string? sourceUnitRef, CancellationToken ct = default);
}

/// <summary>
/// Propiedades, unidades y anuncios vinculados. Reglas: nada se borra (solo se desactiva); la moneda y la zona
/// horaria quedan fijas cuando la propiedad tiene reservas; el alta de unidades respeta las contratadas.
/// </summary>
public sealed class PropertyService(IDbSessionFactory sessions) : IPropertyService
{
    public async Task<IReadOnlyList<PropertySummary>> ListAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<PropertySummary>(new CommandDefinition(
            """
            SELECT p.property_id AS PropertyId, p.name AS Name, p.city AS City, p.currency AS Currency, p.status_code AS StatusCode,
                   (SELECT COUNT(*) FROM ops.unit AS u WHERE u.tenant_id = p.tenant_id AND u.property_id = p.property_id AND u.status_code = 'active') AS ActiveUnits,
                   (SELECT COUNT(*) FROM ops.unit AS u WHERE u.tenant_id = p.tenant_id AND u.property_id = p.property_id) AS TotalUnits
            FROM ops.property AS p
            ORDER BY CASE WHEN p.status_code = 'active' THEN 0 ELSE 1 END, p.name;
            """, cancellationToken: ct))).ToList();
    }

    public async Task<PropertyDetail?> GetAsync(TenantScope scope, int propertyId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return await GetAsync(session.Connection, null, propertyId, ct);
    }

    private static Task<PropertyDetail?> GetAsync(SqlConnection db, SqlTransaction? tx, int propertyId, CancellationToken ct)
        => db.QuerySingleOrDefaultAsync<PropertyDetail>(new CommandDefinition(
            """
            SELECT p.property_id AS PropertyId, p.name AS Name, p.city AS City, p.country_code AS CountryCode,
                   p.time_zone AS TimeZone, p.currency AS Currency,
                   p.exclude_owner_block_from_availability AS ExcludeOwnerBlock, p.status_code AS StatusCode,
                   CAST(CASE WHEN EXISTS (SELECT 1 FROM analytics.reservation AS r WHERE r.tenant_id = p.tenant_id AND r.property_id = p.property_id)
                        THEN 1 ELSE 0 END AS BIT) AS HasReservations
            FROM ops.property AS p
            WHERE p.property_id = @propertyId;
            """, new { propertyId }, tx, cancellationToken: ct));

    public async Task<IReadOnlyList<UnitRow>> ListUnitsAsync(TenantScope scope, int propertyId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<UnitRow>(new CommandDefinition(
            """
            SELECT unit_id AS UnitId, name AS Name, CAST(capacity AS INT) AS Capacity, status_code AS StatusCode
            FROM ops.unit
            WHERE property_id = @propertyId
            ORDER BY CASE WHEN status_code = 'active' THEN 0 ELSE 1 END, name;
            """, new { propertyId }, cancellationToken: ct))).ToList();
    }

    public async Task<IReadOnlyList<ListingRow>> ListListingsAsync(TenantScope scope, int propertyId, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return (await session.Connection.QueryAsync<ListingRow>(new CommandDefinition(
            """
            SELECT r.unit_source_ref_id AS UnitSourceRefId, r.unit_id AS UnitId, r.source_system_code AS SourceSystemCode,
                   s.name AS SourceName, r.source_unit_ref AS SourceUnitRef
            FROM ops.unit_source_ref AS r
            INNER JOIN ops.source_system AS s ON s.source_system_code = r.source_system_code
            WHERE r.property_id = @propertyId
            ORDER BY s.name, r.source_unit_ref;
            """, new { propertyId }, cancellationToken: ct))).ToList();
    }

    public async Task<IReadOnlyList<Option>> ListCountriesAsync(CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        return (await session.Connection.QueryAsync<Option>(new CommandDefinition(
            "SELECT country_code AS Code, name AS Name FROM analytics.country ORDER BY name;", cancellationToken: ct))).ToList();
    }

    public async Task<IReadOnlyList<Option>> ListSourceSystemsAsync(CancellationToken ct = default)
    {
        await using var session = await sessions.OpenAsync(DbRole.Portal, null, null, ct);
        return (await session.Connection.QueryAsync<Option>(new CommandDefinition(
            "SELECT source_system_code AS Code, name AS Name FROM ops.source_system ORDER BY name;", cancellationToken: ct))).ToList();
    }

    public async Task<UnitUsage> GetUnitUsageAsync(TenantScope scope, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        return await GetUnitUsageAsync(session.Connection, null, ct);
    }

    /// <summary>Unidades activas del cliente y el tope: las contratadas o, si no se cargaron, el máximo del plan.</summary>
    private static Task<UnitUsage> GetUnitUsageAsync(SqlConnection db, SqlTransaction? tx, CancellationToken ct)
        => db.QuerySingleAsync<UnitUsage>(new CommandDefinition(
            """
            SELECT (SELECT COUNT(*) FROM ops.unit WITH (UPDLOCK, HOLDLOCK) WHERE status_code = 'active') AS ActiveUnits,
                   (SELECT TOP (1) COALESCE(s.contracted_units, pl.max_units)
                    FROM ops.subscription AS s
                    INNER JOIN ops.subscription_plan AS pl ON pl.plan_id = s.plan_id) AS Limit;
            """, transaction: tx, cancellationToken: ct));

    public async Task<OpResult<int>> CreateAsync(TenantScope scope, PropertyInput input, CancellationToken ct = default)
    {
        if (Validate(input) is { } error) return OpResult<int>.Fail(error);

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        try
        {
            var id = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                """
                INSERT INTO ops.property (tenant_id, name, city, country_code, time_zone, currency, exclude_owner_block_from_availability)
                VALUES (@tenantId, @name, @city, @country, @timeZone, @currency, @excludeOwnerBlock);
                SELECT CAST(SCOPE_IDENTITY() AS INT);
                """,
                new
                {
                    tenantId = scope.TenantId, name = input.Name!.Trim(), city = Clean(input.City), country = input.CountryCode,
                    timeZone = input.TimeZone, currency = input.Currency, excludeOwnerBlock = input.ExcludeOwnerBlock,
                }, tx, cancellationToken: ct));
            await Audit.WriteAsync(db, tx, scope, "property.created", "property", id, new { input.Currency, input.TimeZone }, ct);
            await tx.CommitAsync(ct);
            return OpResult<int>.Success(id);
        }
        catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
        {
            return OpResult<int>.Fail("Ya tenés una propiedad con ese nombre.");
        }
        catch (SqlException ex) when (ex.Number == 547)
        {
            return OpResult<int>.Fail("El país elegido no es válido.");
        }
    }

    public async Task<OpResult> UpdateAsync(TenantScope scope, int propertyId, PropertyInput input, CancellationToken ct = default)
    {
        if (Validate(input) is { } error) return OpResult.Fail(error);

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        var current = await GetAsync(db, tx, propertyId, ct);
        if (current is null) return OpResult.Fail("La propiedad no existe.");

        // Con reservas cargadas, cambiar la moneda o la zona horaria dejaría sin sentido los montos y las fechas ya calculados.
        if (current.HasReservations && (input.Currency != current.Currency || input.TimeZone != current.TimeZone))
            return OpResult.Fail("Esta propiedad ya tiene reservas, así que su moneda y su zona horaria no se pueden cambiar. Si necesitás corregirlas, escribinos.");

        try
        {
            await db.ExecuteAsync(new CommandDefinition(
                """
                UPDATE ops.property
                SET name = @name, city = @city, country_code = @country, time_zone = @timeZone, currency = @currency,
                    exclude_owner_block_from_availability = @excludeOwnerBlock, updated_at_utc = SYSUTCDATETIME()
                WHERE property_id = @propertyId;
                """,
                new
                {
                    propertyId, name = input.Name!.Trim(), city = Clean(input.City), country = input.CountryCode,
                    timeZone = input.TimeZone, currency = input.Currency, excludeOwnerBlock = input.ExcludeOwnerBlock,
                }, tx, cancellationToken: ct));

            if (input.ExcludeOwnerBlock != current.ExcludeOwnerBlock)
                await Recalc.RequestAsync(db, tx, scope, propertyId, "occupancy_policy", ct);
            await Audit.WriteAsync(db, tx, scope, "property.updated", "property", propertyId, null, ct);
            await tx.CommitAsync(ct);
            return OpResult.Success;
        }
        catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
        {
            return OpResult.Fail("Ya tenés otra propiedad con ese nombre.");
        }
        catch (SqlException ex) when (ex.Number == 547)
        {
            return OpResult.Fail("El país elegido no es válido.");
        }
    }

    public async Task<OpResult> SetStatusAsync(TenantScope scope, int propertyId, bool active, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        var rows = await db.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.property SET status_code = @status, updated_at_utc = SYSUTCDATETIME() WHERE property_id = @propertyId AND status_code <> @status;",
            new { propertyId, status = active ? "active" : "inactive" }, tx, cancellationToken: ct));
        if (rows == 0)
            return await GetAsync(db, tx, propertyId, ct) is null ? OpResult.Fail("La propiedad no existe.") : OpResult.Success;

        await Recalc.RequestAsync(db, tx, scope, propertyId, "property_status", ct);
        await Audit.WriteAsync(db, tx, scope, active ? "property.activated" : "property.deactivated", "property", propertyId, null, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    public async Task<OpResult<int>> AddUnitAsync(TenantScope scope, int propertyId, UnitInput input, CancellationToken ct = default)
    {
        if (Validate(input) is { } error) return OpResult<int>.Fail(error);

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);
        if (await GetAsync(db, tx, propertyId, ct) is null) return OpResult<int>.Fail("La propiedad no existe.");

        var usage = await GetUnitUsageAsync(db, tx, ct);
        if (usage.AtLimit) return OpResult<int>.Fail(LimitMessage(usage));

        try
        {
            var id = await db.ExecuteScalarAsync<int>(new CommandDefinition(
                """
                INSERT INTO ops.unit (tenant_id, property_id, name, capacity)
                VALUES (@tenantId, @propertyId, @name, @capacity);
                SELECT CAST(SCOPE_IDENTITY() AS INT);
                """,
                new { tenantId = scope.TenantId, propertyId, name = input.Name!.Trim(), capacity = input.Capacity }, tx, cancellationToken: ct));
            await Recalc.RequestAsync(db, tx, scope, propertyId, "unit_created", ct);
            await Audit.WriteAsync(db, tx, scope, "unit.created", "unit", id, null, ct);
            await tx.CommitAsync(ct);
            return OpResult<int>.Success(id);
        }
        catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
        {
            return OpResult<int>.Fail("Esta propiedad ya tiene una unidad con ese nombre.");
        }
    }

    public async Task<OpResult> UpdateUnitAsync(TenantScope scope, int unitId, UnitInput input, CancellationToken ct = default)
    {
        if (Validate(input) is { } error) return OpResult.Fail(error);

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        try
        {
            var rows = await db.ExecuteAsync(new CommandDefinition(
                "UPDATE ops.unit SET name = @name, capacity = @capacity, updated_at_utc = SYSUTCDATETIME() WHERE unit_id = @unitId;",
                new { unitId, name = input.Name!.Trim(), capacity = input.Capacity }, cancellationToken: ct));
            if (rows == 0) return OpResult.Fail("La unidad no existe.");
            await Audit.WriteAsync(db, null, scope, "unit.updated", "unit", unitId, null, ct);
            return OpResult.Success;
        }
        catch (SqlException ex) when (SqlErrors.IsUniqueViolation(ex))
        {
            return OpResult.Fail("Esta propiedad ya tiene otra unidad con ese nombre.");
        }
    }

    public async Task<OpResult> SetUnitStatusAsync(TenantScope scope, int unitId, bool active, CancellationToken ct = default)
    {
        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        var unit = await db.QuerySingleOrDefaultAsync<UnitState>(new CommandDefinition(
            "SELECT property_id AS PropertyId, status_code AS StatusCode FROM ops.unit WITH (UPDLOCK) WHERE unit_id = @unitId;",
            new { unitId }, tx, cancellationToken: ct));
        if (unit is null) return OpResult.Fail("La unidad no existe.");
        if ((unit.StatusCode == "active") == active) return OpResult.Success;

        // Reactivar cuenta contra las unidades contratadas igual que un alta.
        if (active)
        {
            var usage = await GetUnitUsageAsync(db, tx, ct);
            if (usage.AtLimit) return OpResult.Fail(LimitMessage(usage));
        }

        await db.ExecuteAsync(new CommandDefinition(
            "UPDATE ops.unit SET status_code = @status, updated_at_utc = SYSUTCDATETIME() WHERE unit_id = @unitId;",
            new { unitId, status = active ? "active" : "inactive" }, tx, cancellationToken: ct));
        await Recalc.RequestAsync(db, tx, scope, unit.PropertyId, "unit_status", ct);
        await Audit.WriteAsync(db, tx, scope, active ? "unit.activated" : "unit.deactivated", "unit", unitId, null, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    public async Task<OpResult> LinkListingAsync(TenantScope scope, int unitId, string? sourceSystemCode, string? sourceUnitRef, CancellationToken ct = default)
    {
        var listing = Clean(sourceUnitRef);
        if (listing is null) return OpResult.Fail("Escribí el nombre del anuncio tal como aparece en el archivo.");
        if (listing.Length > 200) return OpResult.Fail("El nombre del anuncio es demasiado largo (máximo 200 caracteres).");
        if (string.IsNullOrWhiteSpace(sourceSystemCode)) return OpResult.Fail("Elegí de qué canal es el anuncio.");

        await using var session = await sessions.OpenTenantAsync(scope, ct);
        var db = session.Connection;
        await using var tx = (SqlTransaction)await db.BeginTransactionAsync(ct);

        var propertyId = await db.ExecuteScalarAsync<int?>(new CommandDefinition(
            "SELECT property_id FROM ops.unit WHERE unit_id = @unitId;", new { unitId }, tx, cancellationToken: ct));
        if (propertyId is null) return OpResult.Fail("La unidad no existe.");
        if (await db.ExecuteScalarAsync<int>(new CommandDefinition(
                "SELECT COUNT(*) FROM ops.source_system WHERE source_system_code = @code;", new { code = sourceSystemCode }, tx, cancellationToken: ct)) == 0)
            return OpResult.Fail("El canal elegido no es válido.");

        // Un anuncio corresponde a una sola unidad: si ya estaba vinculado, se mueve a la unidad elegida.
        var moved = await db.ExecuteAsync(new CommandDefinition(
            """
            UPDATE ops.unit_source_ref
            SET property_id = @propertyId, unit_id = @unitId
            WHERE source_system_code = @code AND source_unit_ref = @listing;
            """, new { propertyId, unitId, code = sourceSystemCode, listing }, tx, cancellationToken: ct));
        if (moved == 0)
        {
            await db.ExecuteAsync(new CommandDefinition(
                """
                INSERT INTO ops.unit_source_ref (tenant_id, property_id, unit_id, source_system_code, source_unit_ref)
                VALUES (@tenantId, @propertyId, @unitId, @code, @listing);
                """, new { tenantId = scope.TenantId, propertyId, unitId, code = sourceSystemCode, listing }, tx, cancellationToken: ct));
        }

        await Audit.WriteAsync(db, tx, scope, moved == 0 ? "listing.linked" : "listing.moved", "unit_source_ref", unitId,
            new { source = sourceSystemCode }, ct);
        await tx.CommitAsync(ct);
        return OpResult.Success;
    }

    private static string LimitMessage(UnitUsage usage)
        => $"Tu plan incluye {usage.Limit} {(usage.Limit == 1 ? "unidad" : "unidades")} y ya las tenés todas en uso. Desactivá una que no alquiles más o escribinos para ampliar el plan.";

    private static string? Validate(PropertyInput input)
    {
        if (string.IsNullOrWhiteSpace(input.Name)) return "Poné un nombre para la propiedad.";
        if (input.Name.Trim().Length > 200) return "El nombre es demasiado largo (máximo 200 caracteres).";
        if (Clean(input.City)?.Length > 100) return "La ciudad es demasiado larga (máximo 100 caracteres).";
        if (input.CountryCode is not { Length: 2 }) return "Elegí un país.";
        if (!ConfigCatalog.IsTimeZone(input.TimeZone)) return "Elegí una zona horaria de la lista.";
        if (!ConfigCatalog.IsCurrency(input.Currency)) return "Elegí una moneda de la lista.";
        return null;
    }

    private static string? Validate(UnitInput input)
    {
        if (string.IsNullOrWhiteSpace(input.Name)) return "Poné un nombre para la unidad.";
        if (input.Name.Trim().Length > 100) return "El nombre es demasiado largo (máximo 100 caracteres).";
        if (input.Capacity is < 1 or > 100) return "La capacidad tiene que estar entre 1 y 100 personas.";
        return null;
    }

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    private sealed class UnitState
    {
        public int PropertyId { get; set; }
        public string StatusCode { get; set; } = "";
    }
}
