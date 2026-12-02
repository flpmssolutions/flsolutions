/*
  Spec: import-processing (validacion). Los procedimientos se ejecutan como app_job con el
  tenant fijado (test_util.run_as_job); las verificaciones se hacen como dbo.
*/
EXEC tSQLt.NewTestClass 'test_upload_validation';
GO

/* Ejecuta la validacion de una carga como app_job; devuelve el error, si hubo. */
CREATE PROCEDURE [test_upload_validation].[validate]
    @tenant_id INT, @upload_id INT, @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_upload_validate @upload_id = ', @upload_id, N';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @error_message OUTPUT;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test una carga en validando queda lista para importar con su historial]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13', @lodging = 300;

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    DECLARE @history INT = (SELECT COUNT(*) FROM ops.upload_status_history WHERE upload_id = @up AND from_status_code = 'validating' AND to_status_code = 'ready_to_import');
    DECLARE @row_status VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'ready_to_import', @status;
    EXEC tSQLt.AssertEquals 1, @history;
    EXEC tSQLt.AssertEquals 'valid', @row_status;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test importar una carga que no fue validada falla sin cambios]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13', @lodging = 300;

    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_upload_import @upload_id = ', @up, N';');
    EXEC [test_util].[run_as_job] @a, @sql, @err OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    DECLARE @reservations INT = (SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'V-1');
    DECLARE @row_status VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up);
    EXEC tSQLt.AssertLike N'%lista para importar%', @err;
    EXEC tSQLt.AssertEquals 'validating', @status;
    EXEC tSQLt.AssertEquals 0, @reservations;
    EXEC tSQLt.AssertEquals 'pending', @row_status;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test sin tenant en la sesion la validacion falla]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;

    EXEC [test_upload_validation].[validate] NULL, @up, @err OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertLike N'%No hay tenant%', @err;
    EXEC tSQLt.AssertEquals 'validating', @status;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test validar una carga de otro tenant falla como si no existiera]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @b, @usb, 'booking', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @b, @up, 1, N'V-1', N'TEST Unidad B', 'confirmed', '2026-03-10', '2026-03-13', @currency = 'USD', @source_system_code = 'booking';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertLike N'%no existe%', @err;
    EXEC tSQLt.AssertEquals 'validating', @status;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test fechas invertidas generan error de rango en check_out]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'V-2', N'TEST Unidad A', 'confirmed', '2026-03-13', '2026-03-10';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 2 AND column_name = N'check_out' AND error_code = 'invalid_date_range');
    DECLARE @row_status VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 2);
    DECLARE @rejected INT = (SELECT rows_rejected FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
    EXEC tSQLt.AssertEquals 'invalid', @row_status;
    EXEC tSQLt.AssertEquals 1, @rejected;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test una fila sin ID de origen es rechazada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'  ', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 2 AND column_name = N'source_reservation_id' AND error_code = 'missing_required_value');
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test un estado sin traducir es estado desconocido]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', NULL, '2026-03-10', '2026-03-13';
    UPDATE staging.reservation SET source_status_raw = N'Pending payment' WHERE upload_id = @up;

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND error_code = 'unknown_status');
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test un anuncio registrado resuelve su unidad y propiedad]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.unit_source_ref (tenant_id, property_id, unit_id, source_system_code, source_unit_ref)
    VALUES (@a, @pa, @ua, 'airbnb', N'Cabaña frente al lago con vista');
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'cabaña FRENTE al lago con vista', 'confirmed', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @unit INT, @property INT, @row_status VARCHAR(20);
    SELECT @unit = unit_id, @property = property_id, @row_status = validation_status FROM staging.reservation WHERE upload_id = @up;
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals @ua, @unit;
    EXEC tSQLt.AssertEquals @pa, @property;
    EXEC tSQLt.AssertEquals 'valid', @row_status;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test un anuncio desconocido es unidad desconocida]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'Loft con jacuzzi', 'confirmed', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND column_name = N'source_unit_ref' AND error_code = 'unknown_unit');
    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
    EXEC tSQLt.AssertEquals 'failed', @status, N'Sin filas validas la carga queda fallida';
END;
GO

CREATE PROCEDURE [test_upload_validation].[test la correspondencia de otro tenant no se usa]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.unit_source_ref (tenant_id, property_id, unit_id, source_system_code, source_unit_ref)
    VALUES (@b, @pb, @ub, 'airbnb', N'Anuncio compartido');
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'Anuncio compartido', 'confirmed', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @unit INT = (SELECT unit_id FROM staging.reservation WHERE upload_id = @up);
    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND error_code = 'unknown_unit');
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals NULL, @unit;
    EXEC tSQLt.AssertEquals 1, @errors;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test una reserva repetida en el archivo conserva la primera fila]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 3, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';
    EXEC [test_util].[add_staging_row] @a, @up, 7, N'V-1', N'TEST Unidad A', 'cancelled', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @row3 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 3);
    DECLARE @row7 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 7);
    DECLARE @dup_errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 7 AND error_code = 'duplicate_row');
    DECLARE @duplicated INT, @rejected INT;
    SELECT @duplicated = rows_duplicated, @rejected = rows_rejected FROM ops.upload_batch WHERE upload_id = @up;
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'valid', @row3;
    EXEC tSQLt.AssertEquals 'invalid', @row7;
    EXEC tSQLt.AssertEquals 1, @dup_errors;
    EXEC tSQLt.AssertEquals 1, @duplicated;
    EXEC tSQLt.AssertEquals 0, @rejected;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test una carga sin filas validas queda fallida y analytics no cambia]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @before INT = (SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a);
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-13', '2026-03-10';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'V-2', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13', @currency = 'XX';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @status VARCHAR(30), @completed DATETIME2(3);
    SELECT @status = status_code, @completed = completed_at_utc FROM ops.upload_batch WHERE upload_id = @up;
    DECLARE @after INT = (SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a);
    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'failed', @status;
    EXEC tSQLt.AssertEquals @before, @after;
    EXEC tSQLt.AssertEquals 2, @errors;
    IF @completed IS NULL EXEC tSQLt.Fail N'Una carga fallida registra su fecha de finalizacion';
END;
GO

CREATE PROCEDURE [test_upload_validation].[test los mensajes salen del catalogo sin datos de la fila]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'SECRETO-123', N'Anuncio de Juan Perez', 'confirmed', '2026-03-10', '2026-03-13';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @mismatch INT = (
        SELECT COUNT(*) FROM ops.upload_row_error AS e
        INNER JOIN ops.upload_error_code AS c ON c.error_code = e.error_code
        WHERE e.upload_id = @up AND (e.message <> c.default_message OR e.message LIKE N'%SECRETO%' OR e.message LIKE N'%Perez%'));
    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
    EXEC tSQLt.AssertEquals 0, @mismatch;
END;
GO

CREATE PROCEDURE [test_upload_validation].[test validar dos veces no duplica los errores]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'V-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'V-2', N'TEST Unidad A', 'confirmed', '2026-03-13', '2026-03-10';

    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;
    UPDATE ops.upload_batch SET status_code = 'validating' WHERE upload_id = @up;   -- la API reenvia a validar
    EXEC [test_upload_validation].[validate] @a, @up, @err OUTPUT;

    DECLARE @errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up);
    DECLARE @rejected INT = (SELECT rows_rejected FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @errors;
    EXEC tSQLt.AssertEquals 1, @rejected;
END;
GO
