/*
  Spec: portal-uploads (proceso en segundo plano). Cubre lo que agrego el WIP de portal-uploads:
  - usp_upload_validate conserva los errores de lectura del lector .NET (invalid_date / invalid_amount).
  - ops.usp_list_pending_work: tenants con cargas o pedidos de recalculo pendientes.
  - analytics.usp_recalc_request_process: atiende un pedido de recalculo del portal.
  Los procedimientos corren como app_job (test_util.run_as_job); las verificaciones, como dbo.
*/
EXEC tSQLt.NewTestClass 'test_background_work';
GO

/* Ejecuta la validacion de una carga como app_job; devuelve el error, si hubo. */
CREATE PROCEDURE [test_background_work].[validate]
    @tenant_id INT, @upload_id INT, @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_upload_validate @upload_id = ', @upload_id, N';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @error_message OUTPUT;
END;
GO

/* Atiende un pedido de recalculo como app_job con fecha fija; devuelve el error, si hubo. */
CREATE PROCEDURE [test_background_work].[process]
    @tenant_id INT, @recalc_request_id INT, @as_of_utc DATETIME2(3), @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_recalc_request_process @recalc_request_id = ', @recalc_request_id,
                                        N', @as_of_utc = ''', CONVERT(VARCHAR(23), @as_of_utc, 126), N''';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @error_message OUTPUT;
END;
GO

/* Tenants que devuelve usp_list_pending_work ejecutado como app_job, limitado a los del test. */
CREATE PROCEDURE [test_background_work].[pending_tenants]
    @tenant_a INT, @tenant_b INT, @a_listed BIT OUTPUT, @b_listed BIT OUTPUT, @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    CREATE TABLE #pending ([tenant_id] INT NOT NULL);
    EXEC [test_util].[run_as_job] NULL, N'INSERT INTO #pending EXEC ops.usp_list_pending_work;', @error_message OUTPUT;
    SET @a_listed = CASE WHEN EXISTS (SELECT 1 FROM #pending WHERE tenant_id = @tenant_a) THEN 1 ELSE 0 END;
    SET @b_listed = CASE WHEN EXISTS (SELECT 1 FROM #pending WHERE tenant_id = @tenant_b) THEN 1 ELSE 0 END;
END;
GO

/* ---------- usp_upload_validate y los errores del lector ---------- */

CREATE PROCEDURE [test_background_work].[test un error de lectura del lector se conserva y deja la fila invalida]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    -- Fila 1: el lector no pudo leer la fecha de entrada (llega NULL) y lo informo. Fila 2: correcta.
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'L-1', N'TEST Unidad A', 'confirmed', NULL, '2026-03-13', @lodging = 300;
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'L-2', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13', @lodging = 300;
    INSERT INTO ops.upload_row_error (tenant_id, upload_id, source_row_number, column_name, error_code, message, suggested_action)
    SELECT @a, @up, 1, N'check_in', c.error_code, c.default_message, c.suggested_action
    FROM ops.upload_error_code AS c WHERE c.error_code = 'invalid_date';

    EXEC [test_background_work].[validate] @a, @up, @err OUTPUT;

    DECLARE @row1 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 1);
    DECLARE @row2 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 2);
    DECLARE @invalid_date INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 1 AND error_code = 'invalid_date');
    DECLARE @missing INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 1 AND error_code = 'missing_required_value' AND column_name = N'check_in');
    DECLARE @status VARCHAR(30) = (SELECT status_code FROM ops.upload_batch WHERE upload_id = @up);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'invalid', @row1;
    EXEC tSQLt.AssertEquals 'valid', @row2;
    EXEC tSQLt.AssertEquals 1, @invalid_date, N'El error del lector se conserva una sola vez';
    EXEC tSQLt.AssertEquals 0, @missing, N'No se suma "falta el dato" sobre la misma celda';
    EXEC tSQLt.AssertEquals 'ready_to_import', @status;
END;
GO

CREATE PROCEDURE [test_background_work].[test revalidar conserva los errores del lector sin duplicarlos y renueva los demas]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    -- Fila 1: monto ilegible (lector). Fila 2: unidad desconocida (la validacion). Fila 3: correcta.
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'L-1', N'TEST Unidad A', 'confirmed', '2026-03-10', '2026-03-13';
    EXEC [test_util].[add_staging_row] @a, @up, 2, N'L-2', N'No existe', 'confirmed', '2026-03-10', '2026-03-13', @lodging = 300;
    EXEC [test_util].[add_staging_row] @a, @up, 3, N'L-3', N'TEST Unidad A', 'confirmed', '2026-03-20', '2026-03-23', @lodging = 300;
    INSERT INTO ops.upload_row_error (tenant_id, upload_id, source_row_number, column_name, error_code, message, suggested_action)
    SELECT @a, @up, 1, N'lodging_amount', c.error_code, c.default_message, c.suggested_action
    FROM ops.upload_error_code AS c WHERE c.error_code = 'invalid_amount';

    EXEC [test_background_work].[validate] @a, @up, @err OUTPUT;
    UPDATE ops.upload_batch SET status_code = 'validating' WHERE upload_id = @up;
    EXEC [test_background_work].[validate] @a, @up, @err OUTPUT;

    DECLARE @total INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up);
    DECLARE @reader INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 1 AND error_code = 'invalid_amount');
    DECLARE @row1 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 1);
    DECLARE @row2_errors INT = (SELECT COUNT(*) FROM ops.upload_row_error WHERE upload_id = @up AND source_row_number = 2);
    DECLARE @row3 VARCHAR(20) = (SELECT validation_status FROM staging.reservation WHERE upload_id = @up AND source_row_number = 3);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 1, @reader;
    EXEC tSQLt.AssertEquals 'invalid', @row1;
    EXEC tSQLt.AssertEquals 1, @row2_errors, N'El error de la validacion se renueva, no se acumula';
    EXEC tSQLt.AssertEquals 'valid', @row3;
    EXEC tSQLt.AssertEquals 2, @total;
END;
GO

/* ---------- ops.usp_list_pending_work ---------- */

CREATE PROCEDURE [test_background_work].[test la lista de trabajo pendiente trae solo tenants con cargas o recalculos pendientes]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    DECLARE @a_listed BIT, @b_listed BIT;
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;

    -- Sin nada pendiente (las cargas de create_two_tenants quedan en 'pending', que el job no atiende).
    EXEC [test_background_work].[pending_tenants] @a, @b, @a_listed OUTPUT, @b_listed OUTPUT, @err OUTPUT;
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 0, @a_listed, N'A sin trabajo';
    EXEC tSQLt.AssertEquals 0, @b_listed, N'B sin trabajo';

    -- A: una carga esperando validacion. B: un pedido de recalculo.
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (@b, @pb, 'unit_status');
    EXEC [test_background_work].[pending_tenants] @a, @b, @a_listed OUTPUT, @b_listed OUTPUT, @err OUTPUT;
    EXEC tSQLt.AssertEquals 1, @a_listed, N'A con carga en validando';
    EXEC tSQLt.AssertEquals 1, @b_listed, N'B con recalculo pendiente';

    -- A lista para importar sigue pendiente; B inactivo deja de aparecer.
    UPDATE ops.upload_batch SET status_code = 'ready_to_import' WHERE upload_id = @up;
    UPDATE ops.tenant SET status_code = 'inactive' WHERE tenant_id = @b;
    EXEC [test_background_work].[pending_tenants] @a, @b, @a_listed OUTPUT, @b_listed OUTPUT, @err OUTPUT;
    EXEC tSQLt.AssertEquals 1, @a_listed, N'A con carga lista para importar';
    EXEC tSQLt.AssertEquals 0, @b_listed, N'B inactivo';
END;
GO

CREATE PROCEDURE [test_background_work].[test el portal y power bi no pueden ejecutar el trabajo en segundo plano]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    DECLARE @list_portal NVARCHAR(4000), @list_bi NVARCHAR(4000), @proc_portal NVARCHAR(4000), @proc_bi NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    EXEC [test_util].[set_context] @tenant_id = @a;

    EXEC [test_util].[run_as] 'test_portal',  N'EXEC ops.usp_list_pending_work;', NULL, NULL, @list_portal OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'EXEC ops.usp_list_pending_work;', NULL, NULL, @list_bi OUTPUT;
    EXEC [test_util].[run_as] 'test_portal',  N'EXEC analytics.usp_recalc_request_process @recalc_request_id = 1;', NULL, NULL, @proc_portal OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'EXEC analytics.usp_recalc_request_process @recalc_request_id = 1;', NULL, NULL, @proc_bi OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertLike N'%permission%', @list_portal;
    EXEC tSQLt.AssertLike N'%permission%', @list_bi;
    EXEC tSQLt.AssertLike N'%permission%', @proc_portal;
    EXEC tSQLt.AssertLike N'%permission%', @proc_bi;
END;
GO

/* ---------- analytics.usp_recalc_request_process ---------- */

CREATE PROCEDURE [test_background_work].[test desactivar una unidad deja de contarla como disponible desde hoy]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @req INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'R-1', N'TEST Unidad A', 'confirmed', '2026-03-01', '2026-03-05', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    UPDATE ops.unit SET status_code = 'inactive' WHERE unit_id = @ua;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (@a, @pa, 'unit_status');
    SET @req = SCOPE_IDENTITY();

    EXEC [test_background_work].[process] @a, @req, '2026-03-15T15:00:00', @err OUTPUT;

    DECLARE @future_available INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua AND calendar_date >= '2026-03-15' AND availability_status_code = 'available');
    DECLARE @past_available INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua AND calendar_date < '2026-03-15' AND availability_status_code = 'available');
    DECLARE @occupied INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua AND availability_status_code = 'occupied');
    DECLARE @kpi_future INT = (SELECT ISNULL(SUM(nights_available), 0) FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date >= '2026-03-15');
    DECLARE @kpi_past INT = (SELECT ISNULL(SUM(nights_available), 0) FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date < '2026-03-15');
    DECLARE @status VARCHAR(20), @processed DATETIME2(3);
    SELECT @status = status_code, @processed = processed_at_utc FROM ops.recalc_request WHERE recalc_request_id = @req;

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 0, @future_available, N'Desde hoy la unidad no se ofrece';
    EXEC tSQLt.AssertEquals 10, @past_available, N'La historia anterior a hoy no se toca (marzo 5 a 14)';
    EXEC tSQLt.AssertEquals 4, @occupied, N'Las noches ocupadas no se tocan';
    EXEC tSQLt.AssertEquals 0, @kpi_future, N'Los KPIs ya no la cuentan desde hoy';
    EXEC tSQLt.AssertEquals 14, @kpi_past, N'Los KPIs anteriores siguen (marzo 1 a 14)';
    EXEC tSQLt.AssertEquals 'done', @status;
    EXEC tSQLt.AssertNotEquals NULL, @processed;
END;
GO

CREATE PROCEDURE [test_background_work].[test reactivar una unidad vuelve a ofrecerla]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @req INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'R-1', N'TEST Unidad A', 'confirmed', '2026-03-01', '2026-03-05', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-15T15:00:00';

    UPDATE ops.unit SET status_code = 'inactive' WHERE unit_id = @ua;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (@a, @pa, 'unit_status');
    SET @req = SCOPE_IDENTITY();
    EXEC [test_background_work].[process] @a, @req, '2026-03-15T15:00:00', @err OUTPUT;

    UPDATE ops.unit SET status_code = 'active' WHERE unit_id = @ua;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (@a, NULL, 'unit_status');
    SET @req = SCOPE_IDENTITY();
    EXEC [test_background_work].[process] @a, @req, '2026-03-15T15:00:00', @err OUTPUT;

    DECLARE @march_after INT = (SELECT ISNULL(SUM(nights_available), 0) FROM analytics.kpi_daily WHERE tenant_id = @a AND kpi_date BETWEEN '2026-03-15' AND '2026-03-31');
    DECLARE @status VARCHAR(20) = (SELECT status_code FROM ops.recalc_request WHERE recalc_request_id = @req);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 17, @march_after, N'Marzo 15 a 31 vuelve a estar disponible';
    EXEC tSQLt.AssertEquals 'done', @status;
END;
GO

CREATE PROCEDURE [test_background_work].[test un pedido ya atendido no se vuelve a procesar]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @req INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason, status_code, processed_at_utc)
    VALUES (@a, @pa, 'unit_status', 'done', '2026-01-01T00:00:00');
    SET @req = SCOPE_IDENTITY();

    EXEC [test_background_work].[process] @a, @req, '2026-03-15T15:00:00', @err OUTPUT;

    DECLARE @processed DATETIME2(3) = (SELECT processed_at_utc FROM ops.recalc_request WHERE recalc_request_id = @req);
    DECLARE @calendar INT = (SELECT COUNT(*) FROM analytics.unit_availability_daily WHERE tenant_id = @a);
    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @untouched BIT = CASE WHEN @processed = '2026-01-01T00:00:00' THEN 1 ELSE 0 END;
    EXEC tSQLt.AssertEquals 1, @untouched, N'La fecha de atencion no cambia';
    EXEC tSQLt.AssertEquals 0, @calendar, N'No recalculo nada';
END;
GO

CREATE PROCEDURE [test_background_work].[test el pedido de otro tenant no existe y sin tenant falla]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @req INT, @err_other NVARCHAR(4000), @err_none NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    INSERT INTO ops.recalc_request (tenant_id, property_id, reason) VALUES (@b, @pb, 'unit_status');
    SET @req = SCOPE_IDENTITY();

    EXEC [test_background_work].[process] @a, @req, '2026-03-15T15:00:00', @err_other OUTPUT;
    EXEC [test_background_work].[process] NULL, @req, '2026-03-15T15:00:00', @err_none OUTPUT;

    DECLARE @status VARCHAR(20) = (SELECT status_code FROM ops.recalc_request WHERE recalc_request_id = @req);
    EXEC tSQLt.AssertLike N'%no existe%', @err_other;
    EXEC tSQLt.AssertLike N'%No hay tenant%', @err_none;
    EXEC tSQLt.AssertEquals 'pending', @status;
END;
GO

/* ---------- analytics.usp_tenant_daily_refresh ---------- */

/* Pasada diaria como app_job con fecha fija; devuelve el error, si hubo. */
CREATE PROCEDURE [test_background_work].[daily]
    @tenant_id INT, @as_of_utc DATETIME2(3), @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    DECLARE @sql NVARCHAR(400) = CONCAT(N'EXEC analytics.usp_tenant_daily_refresh @as_of_utc = ''', CONVERT(VARCHAR(23), @as_of_utc, 126), N''';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @error_message OUTPUT;
END;
GO

CREATE PROCEDURE [test_background_work].[test la pasada diaria pasa a in house la reserva que entra hoy]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'D-1', N'TEST Unidad A', 'confirmed', '2026-03-15', '2026-03-18', @lodging = 300;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-10T15:00:00';

    EXEC [test_background_work].[daily] @a, '2026-03-15T15:00:00', @err OUTPUT;

    DECLARE @status VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE tenant_id = @a AND source_reservation_id = N'D-1');
    DECLARE @history INT = (SELECT COUNT(*) FROM analytics.reservation_status_history AS h
                            INNER JOIN analytics.reservation AS r ON r.reservation_id = h.reservation_id
                            WHERE r.tenant_id = @a AND r.source_reservation_id = N'D-1'
                              AND h.to_status_code = 'in_house' AND h.origin = 'system');
    DECLARE @b_reservation VARCHAR(30) = (SELECT effective_status_code FROM analytics.reservation WHERE reservation_id = @rb);
    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEquals 'in_house', @status;
    EXEC tSQLt.AssertEquals 1, @history;
    EXEC tSQLt.AssertEquals 'confirmed', @b_reservation, N'El otro tenant no se toca';
END;
GO

CREATE PROCEDURE [test_background_work].[test la pasada diaria extiende el calendario a doce meses despues de hoy]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'D-1', N'TEST Unidad A', 'confirmed', '2026-03-01', '2026-03-05', @lodging = 400;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-10T15:00:00';

    DECLARE @before DATE = (SELECT MAX(calendar_date) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua);
    EXEC [test_background_work].[daily] @a, '2026-04-15T15:00:00', @err OUTPUT;
    DECLARE @after DATE = (SELECT MAX(calendar_date) FROM analytics.unit_availability_daily WHERE tenant_id = @a AND unit_id = @ua);
    DECLARE @kpi_last DATE = (SELECT MAX(kpi_date) FROM analytics.kpi_daily WHERE tenant_id = @a);

    EXEC tSQLt.AssertEquals NULL, @err;
    DECLARE @march DATE = '2027-03-31', @april DATE = '2027-04-30';
    EXEC tSQLt.AssertEquals @march, @before;
    EXEC tSQLt.AssertEquals @april, @after;
    EXEC tSQLt.AssertEquals @april, @kpi_last, N'Los KPIs cubren el calendario nuevo';
END;
GO

CREATE PROCEDURE [test_background_work].[test una segunda pasada diaria el mismo dia no cambia nada]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT, @up INT, @err NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_upload] @a, @usa, 'airbnb', @up OUTPUT;
    EXEC [test_util].[add_staging_row] @a, @up, 1, N'D-1', N'TEST Unidad A', 'confirmed', '2026-03-15', '2026-03-18', @lodging = 300;
    EXEC [test_util].[validate_and_import] @a, @up, '2026-03-10T15:00:00';

    EXEC [test_background_work].[daily] @a, '2026-03-15T15:00:00', @err OUTPUT;

    SELECT kpi_date, property_id, nights_available, nights_occupied, lodging_revenue INTO #kpi_first FROM analytics.kpi_daily WHERE tenant_id = @a;
    SELECT calendar_date, unit_id, availability_status_code INTO #cal_first FROM analytics.unit_availability_daily WHERE tenant_id = @a;
    DECLARE @history_first INT = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);

    EXEC [test_background_work].[daily] @a, '2026-03-15T20:00:00', @err OUTPUT;

    SELECT kpi_date, property_id, nights_available, nights_occupied, lodging_revenue INTO #kpi_second FROM analytics.kpi_daily WHERE tenant_id = @a;
    SELECT calendar_date, unit_id, availability_status_code INTO #cal_second FROM analytics.unit_availability_daily WHERE tenant_id = @a;
    DECLARE @history_second INT = (SELECT COUNT(*) FROM analytics.reservation_status_history WHERE tenant_id = @a);

    EXEC tSQLt.AssertEquals NULL, @err;
    EXEC tSQLt.AssertEqualsTable '#kpi_first', '#kpi_second';
    EXEC tSQLt.AssertEqualsTable '#cal_first', '#cal_second';
    EXEC tSQLt.AssertEquals @history_first, @history_second;
END;
GO

CREATE PROCEDURE [test_background_work].[test la pasada diaria sin tenant falla]
AS
BEGIN
    DECLARE @err NVARCHAR(4000);
    EXEC [test_background_work].[daily] NULL, '2026-03-15T15:00:00', @err OUTPUT;
    EXEC tSQLt.AssertLike N'%No hay tenant%', @err;
END;
GO

CREATE PROCEDURE [test_background_work].[test el portal y power bi no pueden derivar estados ni hacer la pasada diaria]
AS
BEGIN
    DECLARE @a INT, @b INT, @pa INT, @pb INT, @ua INT, @ub INT, @usa INT, @usb INT, @upa INT, @upb INT, @ra INT, @rb INT;
    DECLARE @status_portal NVARCHAR(4000), @status_bi NVARCHAR(4000), @daily_portal NVARCHAR(4000), @daily_bi NVARCHAR(4000);
    EXEC [test_util].[create_two_tenants] @a OUTPUT, @b OUTPUT, @pa OUTPUT, @pb OUTPUT, @ua OUTPUT, @ub OUTPUT, @usa OUTPUT, @usb OUTPUT, @upa OUTPUT, @upb OUTPUT, @ra OUTPUT, @rb OUTPUT;
    EXEC [test_util].[create_role_users];
    EXEC [test_util].[set_context] @tenant_id = @a;

    EXEC [test_util].[run_as] 'test_portal',  N'EXEC analytics.usp_reservation_refresh_effective_status;', NULL, NULL, @status_portal OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'EXEC analytics.usp_reservation_refresh_effective_status;', NULL, NULL, @status_bi OUTPUT;
    EXEC [test_util].[run_as] 'test_portal',  N'EXEC analytics.usp_tenant_daily_refresh;', NULL, NULL, @daily_portal OUTPUT;
    EXEC [test_util].[run_as] 'test_powerbi', N'EXEC analytics.usp_tenant_daily_refresh;', NULL, NULL, @daily_bi OUTPUT;
    EXEC [test_util].[set_context];

    EXEC tSQLt.AssertLike N'%permission%', @status_portal;
    EXEC tSQLt.AssertLike N'%permission%', @status_bi;
    EXEC tSQLt.AssertLike N'%permission%', @daily_portal;
    EXEC tSQLt.AssertLike N'%permission%', @daily_bi;
END;
GO
