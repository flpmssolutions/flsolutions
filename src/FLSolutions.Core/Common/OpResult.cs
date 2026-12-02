using System.Data;
using System.Text.Json;
using Dapper;
using FLSolutions.Core.Tenancy;
using Microsoft.Data.SqlClient;

namespace FLSolutions.Core.Common;

/// <summary>Resultado de una operación: salió bien, o no se hizo y hay un motivo para mostrarle al usuario.</summary>
public sealed record OpResult(bool Ok, string? Error = null)
{
    public static readonly OpResult Success = new(true);
    public static OpResult Fail(string error) => new(false, error);
}

public sealed record OpResult<T>(bool Ok, T? Value, string? Error = null)
{
    public static OpResult<T> Success(T value) => new(true, value);
    public static OpResult<T> Fail(string error) => new(false, default, error);
}

public static class SqlErrors
{
    /// <summary>Violación de índice o restricción única (nombre repetido, por ejemplo).</summary>
    public static bool IsUniqueViolation(SqlException ex) => ex.Number is 2601 or 2627;
}

/// <summary>Registro de acciones sensibles en <c>ops.audit_event</c>, dentro de la misma transacción que el cambio.</summary>
public static class Audit
{
    public static Task WriteAsync(SqlConnection db, IDbTransaction? tx, TenantScope scope, string action,
        string resourceType, object? resourceId, object? details = null, CancellationToken ct = default)
        => db.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO ops.audit_event (tenant_id, actor_kind, actor_user_account_id, action, resource_type, resource_id, details)
            VALUES (@tenantId, 'user', @userId, @action, @resourceType, @resourceId, @details);
            """,
            new
            {
                tenantId = scope.TenantId,
                userId = scope.UserAccountId,
                action,
                resourceType,
                resourceId = resourceId?.ToString(),
                details = details is null ? null : JsonSerializer.Serialize(details),
            },
            tx, cancellationToken: ct));
}

/// <summary>Pedidos de recálculo para el proceso en segundo plano (el portal no puede ejecutar los cálculos).</summary>
public static class Recalc
{
    public static Task RequestAsync(SqlConnection db, IDbTransaction? tx, TenantScope scope, int? propertyId, string reason,
        CancellationToken ct = default)
        => db.ExecuteAsync(new CommandDefinition(
            """
            INSERT INTO ops.recalc_request (tenant_id, property_id, reason, requested_by_user_account_id)
            VALUES (@tenantId, @propertyId, @reason, @userId);
            """,
            new { tenantId = scope.TenantId, propertyId, reason, userId = scope.UserAccountId },
            tx, cancellationToken: ct));
}
