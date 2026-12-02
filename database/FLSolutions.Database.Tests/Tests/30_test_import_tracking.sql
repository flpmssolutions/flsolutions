/* Spec: import-tracking */
EXEC tSQLt.NewTestClass 'test_import_tracking';
GO

CREATE PROCEDURE [test_import_tracking].[test el catalogo tiene los 12 estados con su grupo de UI]
AS
BEGIN
    SELECT status_code, ui_group INTO #actual FROM ops.upload_status;
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES
        ('pending', 'processing'), ('received', 'processing'), ('analyzing', 'processing'),
        ('requires_mapping', 'needs_review'), ('requires_confirmation', 'needs_review'),
        ('validating', 'processing'), ('ready_to_import', 'processing'), ('processing', 'processing'),
        ('completed_with_warnings', 'completed'), ('completed', 'completed'),
        ('failed', 'with_errors'), ('cancelled', 'cancelled');
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_import_tracking].[test una carga nueva queda pendiente con su historial inicial]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @upa);
    DECLARE @hist INT = (SELECT COUNT(*) FROM ops.upload_status_history WHERE upload_id = @upa AND from_status_code IS NULL AND to_status_code = 'pending');
    EXEC tSQLt.AssertEquals 'pending', @status;
    EXEC tSQLt.AssertEquals 1, @hist;
END;
GO

CREATE PROCEDURE [test_import_tracking].[test un estado inexistente es rechazado]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    BEGIN TRY
        UPDATE ops.upload_batch SET status_code = 'uploaded_ok' WHERE upload_id = @upa;
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    EXEC tSQLt.AssertEquals 547, @errno;
END;
GO

CREATE PROCEDURE [test_import_tracking].[test cada transicion queda registrada con su actor]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    -- Sin usuario en la sesion: actor "system".
    EXEC [test_util].[set_context] @tenant_id = @a;
    UPDATE ops.upload_batch SET status_code = 'received' WHERE upload_id = @upa;
    -- Con usuario en la sesion: actor "user".
    EXEC [test_util].[set_context] @tenant_id = @a, @user_id = @usa;
    UPDATE ops.upload_batch SET status_code = 'analyzing' WHERE upload_id = @upa;
    -- Actualizar sin cambiar el estado no agrega historial.
    UPDATE ops.upload_batch SET rows_read = 10 WHERE upload_id = @upa;
    EXEC [test_util].[set_context];

    SELECT from_status_code, to_status_code, actor_kind, actor_user_account_id
    INTO #actual
    FROM ops.upload_status_history WHERE upload_id = @upa;

    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES (NULL, 'pending', 'system', NULL), ('pending', 'received', 'system', NULL), ('received', 'analyzing', 'user', @usa);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_import_tracking].[test rechazo por falta de ID de origen]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    UPDATE ops.upload_batch SET status_code = 'failed', error_code = 'missing_source_id' WHERE upload_id = @upa;

    DECLARE @group VARCHAR(30) = (SELECT s.ui_group FROM ops.upload_batch AS u JOIN ops.upload_status AS s ON s.status_code = u.status_code WHERE u.upload_id = @upa);
    DECLARE @upload_level BIT = (SELECT is_upload_level FROM ops.upload_error_code WHERE error_code = 'missing_source_id');
    DECLARE @staged INT = (SELECT COUNT(*) FROM staging.reservation WHERE upload_id = @upa);
    EXEC tSQLt.AssertEquals 'with_errors', @group;
    EXEC tSQLt.AssertEquals 1, @upload_level, N'missing_source_id rechaza la carga completa';
    EXEC tSQLt.AssertEquals 0, @staged;
END;
GO

CREATE PROCEDURE [test_import_tracking].[test una version de mapeo no se puede modificar ni borrar]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @mv INT = (SELECT mapping_version_id FROM ops.upload_batch WHERE upload_id = @upa);
    DECLARE @update_error NVARCHAR(4000), @delete_error NVARCHAR(4000);

    BEGIN TRY
        UPDATE ops.mapping_version SET source_id_column = N'Otra' WHERE mapping_version_id = @mv;
    END TRY
    BEGIN CATCH
        SET @update_error = ERROR_MESSAGE();
    END CATCH;
    BEGIN TRY
        DELETE FROM ops.mapping_version WHERE mapping_version_id = @mv;
    END TRY
    BEGIN CATCH
        SET @delete_error = ERROR_MESSAGE();
    END CATCH;

    IF @update_error NOT LIKE N'%inmutables%' OR @update_error IS NULL EXEC tSQLt.Fail N'El UPDATE debio rechazarse';
    IF @delete_error NOT LIKE N'%inmutables%' OR @delete_error IS NULL EXEC tSQLt.Fail N'El DELETE debio rechazarse';
    DECLARE @column NVARCHAR(200) = (SELECT source_id_column FROM ops.mapping_version WHERE mapping_version_id = @mv);
    EXEC tSQLt.AssertEquals N'Codigo', @column;
END;
GO

CREATE PROCEDURE [test_import_tracking].[test corregir un mapeo crea una version nueva y las cargas viejas siguen en la anterior]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @v1 INT, @mapping INT, @v2 INT;
    SELECT @v1 = mv.mapping_version_id, @mapping = mv.import_mapping_id
    FROM ops.upload_batch AS u JOIN ops.mapping_version AS mv ON mv.mapping_version_id = u.mapping_version_id
    WHERE u.upload_id = @upa;

    INSERT INTO ops.mapping_version (tenant_id, import_mapping_id, version_number, source_id_column, column_map)
    VALUES (@a, @mapping, 2, N'Codigo de confirmacion', N'{}');
    SET @v2 = SCOPE_IDENTITY();

    DECLARE @upload_version INT = (SELECT mapping_version_id FROM ops.upload_batch WHERE upload_id = @upa);
    EXEC tSQLt.AssertEquals @v1, @upload_version;
    IF @v2 IS NULL OR @v2 = @v1 EXEC tSQLt.Fail N'Debio crearse la version 2';
END;
GO

CREATE PROCEDURE [test_import_tracking].[test un mapeo sin columna de ID de origen es rechazado]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    DECLARE @mapping INT = (SELECT TOP (1) import_mapping_id FROM ops.import_mapping WHERE tenant_id = @a);
    DECLARE @e1 INT, @e2 INT;

    BEGIN TRY
        INSERT INTO ops.mapping_version (tenant_id, import_mapping_id, version_number, source_id_column, column_map) VALUES (@a, @mapping, 3, N'   ', N'{}');
    END TRY
    BEGIN CATCH SET @e1 = ERROR_NUMBER(); END CATCH;
    BEGIN TRY
        INSERT INTO ops.mapping_version (tenant_id, import_mapping_id, version_number, source_id_column, column_map) VALUES (@a, @mapping, 4, NULL, N'{}');
    END TRY
    BEGIN CATCH SET @e2 = ERROR_NUMBER(); END CATCH;

    EXEC tSQLt.AssertEquals 547, @e1, N'Columna de ID de origen en blanco';
    EXEC tSQLt.AssertEquals 515, @e2, N'Columna de ID de origen nula';
END;
GO

CREATE PROCEDURE [test_import_tracking].[test los errores por fila quedan asociados a su carga del mismo tenant]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @errno INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    INSERT INTO ops.upload_row_error (tenant_id, upload_id, source_row_number, column_name, error_code, message)
    VALUES (@a, @upa, 7, N'Fecha de inicio', 'invalid_date', N'La fecha no se pudo interpretar.');
    BEGIN TRY
        INSERT INTO ops.upload_row_error (tenant_id, upload_id, source_row_number, error_code, message)
        VALUES (@a, @upb, 1, 'invalid_date', N'x');
    END TRY
    BEGIN CATCH SET @errno = ERROR_NUMBER(); END CATCH;

    DECLARE @n INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @upa AND source_row_number = 7 AND error_code = 'invalid_date');
    EXEC tSQLt.AssertEquals 1, @n;
    EXEC tSQLt.AssertEquals 547, @errno, N'Un error no puede apuntar a una carga de otro tenant';
END;
GO

CREATE PROCEDURE [test_import_tracking].[test una fila en espera conserva carga fila huella y estado pendiente]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    INSERT INTO staging.reservation (tenant_id, upload_id, source_row_number, row_hash, source_system_code, source_reservation_id)
    VALUES (@a, @upa, 2, HASHBYTES('SHA2_256', N'fila 2'), 'airbnb', N'HM999');

    DECLARE @status VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @upa AND source_row_number = 2);
    EXEC tSQLt.AssertEquals 'pending', @status;
END;
GO
