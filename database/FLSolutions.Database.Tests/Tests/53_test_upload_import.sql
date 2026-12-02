/*
  Spec: import-processing (importacion). Proceso real como app_job con fechas fijas.
  "Importar una carga no validada" esta cubierto en test_upload_validation.
*/
EXEC tSQLt.NewTestClass 'test_upload_import';
GO

CREATE PROCEDURE [test_upload_import].[test una carga parcial actualiza lo que trae y no borra lo demas]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[add_staging_row] @a, @up1, 2, N'Y', N'TEST Unidad A', 'confirmed', '2026-04-20', '2026-04-22', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 5, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-13', @lodging = 150;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @x_upload INT, @x_row INT, @x_out DATE, @x_lodging DECIMAL(19, 4), @y_upload INT, @y_exists INT;
    SELECT @x_upload = last_upload_id, @x_row = last_source_row_number, @x_out = check_out, @x_lodging = lodging_amount
    FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'X';
    SELECT @y_upload = last_upload_id, @y_exists = COUNT(*) OVER () FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'Y';
    DECLARE @x_nights INT = (SELECT COUNT(*) FROM analytics.reservation_night n INNER JOIN analytics.reservation r ON r.reservation_id = n.reservation_id WHERE r.tenant_id = @a AND r.source_reservation_id = N'X');
    DECLARE @expected_out DATE = '2026-04-13';

    EXEC tSQLt.AssertEquals @up2, @x_upload;
    EXEC tSQLt.AssertEquals 5, @x_row;
    EXEC tSQLt.AssertEquals @expected_out, @x_out;
    EXEC tSQLt.AssertEquals 150.0000, @x_lodging;
    EXEC tSQLt.AssertEquals 3, @x_nights;
    EXEC tSQLt.AssertEquals 1, @y_exists, N'Y no viene en el archivo y sigue existiendo';
    EXEC tSQLt.AssertEquals @up1, @y_upload;
END;
GO

CREATE PROCEDURE [test_upload_import].[test importar dos veces el mismo contenido no cambia nada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100, @country = 'AR', @adults = 2;
    EXEC [test_util].[add_staging_row] @a, @up1, 2, N'Y', N'TEST Unidad A', 'cancelled', '2026-04-20', '2026-04-22', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';

    DECLARE @nights1 INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE tenant_id = @a);
    DECLARE @history1 INT = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);
    DECLARE @avail1 INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a);
    DECLARE @updated1 DATETIME2(3) = (SELECT MAX(updated_at_utc) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id IN (N'X', N'Y'));

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100, @country = 'AR', @adults = 2;
    EXEC [test_util].[add_staging_row] @a, @up2, 2, N'Y', N'TEST Unidad A', 'cancelled', '2026-04-20', '2026-04-22', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @nights2 INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE tenant_id = @a);
    DECLARE @history2 INT = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);
    DECLARE @avail2 INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a);
    DECLARE @updated2 DATETIME2(3) = (SELECT MAX(updated_at_utc) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id IN (N'X', N'Y'));
    DECLARE @last_upload INT = (SELECT MAX(last_upload_id) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id IN (N'X', N'Y'));
    DECLARE @status VARCHAR(30), @accepted INT;
    SELECT @status = status_code, @accepted = rows_accepted FROM ops.upload_batch WHERE upload_id = @up2;

    EXEC tSQLt.AssertEquals @nights1, @nights2;
    EXEC tSQLt.AssertEquals @history1, @history2;
    EXEC tSQLt.AssertEquals @avail1, @avail2;
    EXEC tSQLt.AssertEquals @updated1, @updated2;
    EXEC tSQLt.AssertEquals @up1, @last_upload, N'Filas identicas no tocan ni la procedencia';
    EXEC tSQLt.AssertEquals 'completed', @status;
    EXEC tSQLt.AssertEquals 2, @accepted;
END;
GO

CREATE PROCEDURE [test_upload_import].[test un archivo nuevo corrige un estado derivado por el sistema]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-03-14', '2026-03-18', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';   -- el sistema la pasa a In-House

    DECLARE @derived VARCHAR(30), @derived_origin VARCHAR(10);
    SELECT @derived = effective_status_code, @derived_origin = effective_status_origin FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'X';

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'X', N'TEST Unidad A', 'no_show', '2026-03-14', '2026-03-18', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @status VARCHAR(30), @origin VARCHAR(10), @source VARCHAR(30), @id INT;
    SELECT @id = reservation_id, @status = effective_status_code, @origin = effective_status_origin, @source = source_status_code
    FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'X';
    DECLARE @history INT = (SELECT COUNT(*) FROM analytics.reservation_status_history
                            WHERE reservation_id = @id AND from_status_code = 'in_house' AND to_status_code = 'no_show' AND origin = 'file' AND upload_id = @up2);
    DECLARE @nights INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE reservation_id = @id);

    EXEC tSQLt.AssertEquals 'in_house', @derived;
    EXEC tSQLt.AssertEquals 'system', @derived_origin;
    EXEC tSQLt.AssertEquals 'no_show', @status;
    EXEC tSQLt.AssertEquals 'file', @origin;
    EXEC tSQLt.AssertEquals 'no_show', @source;
    EXEC tSQLt.AssertEquals 1, @history;
    EXEC tSQLt.AssertEquals 0, @nights, N'Un no-show no ocupa noches';
END;
GO

CREATE PROCEDURE [test_upload_import].[test una confirmada con fechas pasadas termina completada con historial de archivo y sistema]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-03-01', '2026-03-04', @lodging = 300;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @id INT, @status VARCHAR(30);
    SELECT @id = reservation_id, @status = effective_status_code FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'X';

    SELECT from_status_code, to_status_code, origin, CASE WHEN upload_id IS NULL THEN 0 ELSE 1 END AS has_upload
    INTO #actual FROM analytics.reservation_status_history WHERE reservation_id = @id;
    SELECT TOP (0) * INTO #expected FROM #actual;
    INSERT INTO #expected VALUES (NULL, 'confirmed', 'file', 1), ('confirmed', 'completed', 'system', 0);

    EXEC tSQLt.AssertEquals 'completed', @status;
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_upload_import].[test el perfil del huesped guarda solo los datos minimos]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @country = 'br', @adults = 2, @children = 1;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'Y', N'TEST Unidad A', 'confirmed', '2026-04-20', '2026-04-22', @age_band = '30-40';
    EXEC [test_util].[add_staging_row] @a, @up, 3, N'Z', N'TEST Unidad A', 'confirmed', '2026-04-25', '2026-04-27';
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    SELECT r.source_reservation_id, g.country_code, g.origin_city, g.age_band_code, g.adults, g.children
    INTO #actual
    FROM analytics.guest_profile AS g
    INNER JOIN analytics.reservation AS r ON r.reservation_id = g.reservation_id
    WHERE g.tenant_id = @a;
    SELECT TOP (0) * INTO #expected FROM #actual;
    -- Y: rango etario fuera del catalogo se guarda vacio sin rechazar la fila. Z: sin datos, sin perfil.
    INSERT INTO #expected VALUES (N'X', 'BR', NULL, NULL, 2, 1), (N'Y', NULL, NULL, NULL, NULL, NULL);
    EXEC tSQLt.AssertEqualsTable '#expected', '#actual';
END;
GO

CREATE PROCEDURE [test_upload_import].[test una reserva que se cancela queda sin noches y libera la disponibilidad]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'X', N'TEST Unidad A', 'cancelled', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @nights INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE tenant_id = @a);
    DECLARE @occupied INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND availability_status_code = 'occupied');
    EXEC tSQLt.AssertEquals 0, @nights;
    EXEC tSQLt.AssertEquals 0, @occupied;
END;
GO

CREATE PROCEDURE [test_upload_import].[test reasignar la unidad mueve noches y disponibilidad]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT, @ua2 INT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.unit (tenant_id, property_id, name) VALUES (@a, @pa, N'TEST Unidad A2');
    SET @ua2 = SCOPE_IDENTITY();
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'X', N'TEST Unidad A2', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up2, '2026-03-16T15:00:00';

    DECLARE @nights_a2 INT = (SELECT COUNT(*) FROM analytics.reservation_night WHERE tenant_id = @a AND unit_id = @ua2);
    DECLARE @occ_a INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua AND availability_status_code = 'occupied');
    DECLARE @occ_a2 INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua2 AND availability_status_code = 'occupied');
    EXEC tSQLt.AssertEquals 2, @nights_a2;
    EXEC tSQLt.AssertEquals 0, @occ_a;
    EXEC tSQLt.AssertEquals 2, @occ_a2;
END;
GO

CREATE PROCEDURE [test_upload_import].[test una carga con una fila rechazada termina completada con observaciones]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @i INT = 1;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    WHILE @i <= 9
    BEGIN
        DECLARE @id NVARCHAR(10) = CONCAT(N'R-', @i), @in DATE = DATEADD(DAY, @i * 3, '2026-04-01');
        DECLARE @out DATE = DATEADD(DAY, 2, @in);
        EXEC [test_util].[add_staging_row] @a, @up, @i, @id, N'TEST Unidad A', 'confirmed', @in, @out, @lodging = 100;
        SET @i += 1;
    END;
    EXEC [test_util].[add_staging_row] @a, @up, 10, N'R-10', N'TEST Unidad A', 'confirmed', NULL, '2026-06-01';

    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    DECLARE @status VARCHAR(30), @read INT, @accepted INT, @rejected INT, @completed DATETIME2(3);
    SELECT @status = status_code, @read = rows_read, @accepted = rows_accepted, @rejected = rows_rejected, @completed = completed_at_utc
    FROM ops.upload_batch WHERE upload_id = @up;
    DECLARE @integrated INT = (SELECT COUNT(*) FROM staging.reservation WHERE upload_id = @up AND validation_status = 'integrated');
    DECLARE @invalid INT = (SELECT COUNT(*) FROM staging.reservation WHERE upload_id = @up AND validation_status = 'invalid');

    EXEC tSQLt.AssertEquals 'completed_with_warnings', @status;
    EXEC tSQLt.AssertEquals 10, @read;
    EXEC tSQLt.AssertEquals 9, @accepted;
    EXEC tSQLt.AssertEquals 1, @rejected;
    EXEC tSQLt.AssertEquals 9, @integrated;
    EXEC tSQLt.AssertEquals 1, @invalid;
    IF @completed IS NULL EXEC tSQLt.Fail N'La carga registra su fecha de finalizacion';
END;
GO

CREATE PROCEDURE [test_upload_import].[test un fallo durante la importacion deshace todo y deja la carga fallida]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up1 INT, @up2 INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up1 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up1, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-12', @lodging = 100;
    EXEC [test_util].[validate_and_import] @a, @up1, '2026-03-15T15:00:00';

    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up2 OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up2, 1, N'X', N'TEST Unidad A', 'confirmed', '2026-04-10', '2026-04-14', @lodging = 999;
    EXEC [test_util].[add_staging_row] @a, @up2, 2, N'Z', N'TEST Unidad A', 'confirmed', '2026-05-10', '2026-05-12', @lodging = 100;
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_upload_validate @upload_id = ', @up2, N';');
    EXEC [test_util].[run_as_job] @a, @sql, @err OUTPUT;
    SET @sql = CONCAT(N'EXEC analytics.usp_upload_import @upload_id = ', @up2, N', @as_of_utc = ''2026-03-16T15:00:00'';');
    EXEC [test_util].[run_as_job] @a, @sql, @err OUTPUT, @fail_import = 1;

    DECLARE @x_lodging DECIMAL(19, 4), @x_upload INT;
    SELECT @x_lodging = lodging_amount, @x_upload = last_upload_id FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'X';
    DECLARE @z INT = (SELECT COUNT(*) FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'Z');
    DECLARE @x_nights INT = (SELECT COUNT(*) FROM analytics.reservation_night n INNER JOIN analytics.reservation r ON r.reservation_id = n.reservation_id WHERE r.tenant_id = @a AND r.source_reservation_id = N'X');
    DECLARE @status VARCHAR(30), @error_code VARCHAR(40);
    SELECT @status = status_code, @error_code = error_code FROM ops.upload_batch WHERE upload_id = @up2;

    EXEC tSQLt.AssertLike N'%Fallo simulado%', @err;
    EXEC tSQLt.AssertEquals 100.0000, @x_lodging;
    EXEC tSQLt.AssertEquals @up1, @x_upload;
    EXEC tSQLt.AssertEquals 0, @z;
    EXEC tSQLt.AssertEquals 2, @x_nights;
    EXEC tSQLt.AssertEquals 'failed', @status;
    EXEC tSQLt.AssertEquals 'processing_error', @error_code;
END;
GO
