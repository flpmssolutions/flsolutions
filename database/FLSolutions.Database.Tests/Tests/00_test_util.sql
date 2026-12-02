/*
  Utilidades compartidas por las clases de test (no es una clase de test).
  Todo lo que crean los tests queda dentro de la transaccion de tSQLt y se revierte al terminar.
*/
IF SCHEMA_ID('test_util') IS NULL EXEC (N'CREATE SCHEMA [test_util] AUTHORIZATION [dbo];');
GO

/*
  Crea un usuario de base sin login por rol de aplicacion (test_portal, test_job,
  test_powerbi, test_admin). Llamar desde cada test que impersona.
*/
CREATE OR ALTER PROCEDURE [test_util].[create_role_users]
AS
BEGIN
    SET NOCOUNT ON;
    IF USER_ID('test_portal') IS NULL BEGIN CREATE USER [test_portal] WITHOUT LOGIN; ALTER ROLE [app_portal] ADD MEMBER [test_portal]; END;
    IF USER_ID('test_job') IS NULL BEGIN CREATE USER [test_job] WITHOUT LOGIN; ALTER ROLE [app_job] ADD MEMBER [test_job]; END;
    IF USER_ID('test_powerbi') IS NULL BEGIN CREATE USER [test_powerbi] WITHOUT LOGIN; ALTER ROLE [powerbi_reader] ADD MEMBER [test_powerbi]; END;
    IF USER_ID('test_admin') IS NULL BEGIN CREATE USER [test_admin] WITHOUT LOGIN; ALTER ROLE [platform_admin] ADD MEMBER [test_admin]; END;
END;
GO

CREATE OR ALTER PROCEDURE [test_util].[set_context]
    @tenant_id INT = NULL,
    @user_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC sys.sp_set_session_context @key = N'tenant_id', @value = @tenant_id, @read_only = 0;
    EXEC sys.sp_set_session_context @key = N'user_id', @value = @user_id, @read_only = 0;
END;
GO

/*
  Ejecuta SQL dinamico impersonando a un usuario. El SQL dinamico corta el encadenamiento
  de propiedad, asi que se evaluan los permisos reales del rol (y el RLS, siempre).
  El SQL puede asignar @result (INT). Los errores se devuelven, no se propagan.
  El EXECUTE AS se revierte solo al salir del procedimiento.
*/
CREATE OR ALTER PROCEDURE [test_util].[run_as]
    @user_name SYSNAME,
    @sql NVARCHAR(MAX),
    @result INT = NULL OUTPUT,
    @error_number INT = NULL OUTPUT,
    @error_message NVARCHAR(4000) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @error_number = NULL;
    SET @error_message = NULL;
    EXECUTE AS USER = @user_name;
    BEGIN TRY
        EXEC sys.sp_executesql @sql, N'@result INT OUTPUT', @result = @result OUTPUT;
    END TRY
    BEGIN CATCH
        SET @error_number = ERROR_NUMBER();
        SET @error_message = ERROR_MESSAGE();
    END CATCH;
    REVERT;
END;
GO

/*
  Crea dos tenants completos y distinguibles (como db_owner, que no pasa por el RLS):
  propiedad (hora de Argentina), unidad, usuario + membresia, suscripcion, mapeo, carga
  y una reserva confirmada futura por tenant.
*/
CREATE OR ALTER PROCEDURE [test_util].[create_two_tenants]
    @tenant_a INT OUTPUT, @tenant_b INT OUTPUT,
    @property_a INT OUTPUT, @property_b INT OUTPUT,
    @unit_a INT OUTPUT, @unit_b INT OUTPUT,
    @user_a INT OUTPUT, @user_b INT OUTPUT,
    @upload_a INT OUTPUT, @upload_b INT OUTPUT,
    @reservation_a INT OUTPUT, @reservation_b INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @plan_id INT, @mapping INT, @mv_a INT, @mv_b INT;

    INSERT INTO [ops].[subscription_plan] ([plan_code], [name]) VALUES (CONCAT('t-', LEFT(REPLACE(CAST(NEWID() AS VARCHAR(36)), '-', ''), 28)), N'Plan de test');
    SET @plan_id = SCOPE_IDENTITY();

    INSERT INTO [ops].[tenant] ([name], [base_currency]) VALUES (N'TEST Tenant A', 'ARS');
    SET @tenant_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[tenant] ([name], [base_currency]) VALUES (N'TEST Tenant B', 'USD');
    SET @tenant_b = SCOPE_IDENTITY();

    INSERT INTO [ops].[subscription] ([tenant_id], [plan_id], [status_code], [started_on])
    VALUES (@tenant_a, @plan_id, 'active', '2026-01-01'), (@tenant_b, @plan_id, 'active', '2026-01-01');

    INSERT INTO [ops].[user_account] ([entra_object_id], [email]) VALUES (NEWID(), CONCAT(N'test-a-', NEWID(), N'@test.invalid'));
    SET @user_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[user_account] ([entra_object_id], [email]) VALUES (NEWID(), CONCAT(N'test-b-', NEWID(), N'@test.invalid'));
    SET @user_b = SCOPE_IDENTITY();
    INSERT INTO [ops].[tenant_membership] ([tenant_id], [user_account_id], [role_code])
    VALUES (@tenant_a, @user_a, 'admin'), (@tenant_b, @user_b, 'admin');

    INSERT INTO [ops].[property] ([tenant_id], [name], [currency]) VALUES (@tenant_a, N'TEST Propiedad A', 'ARS');
    SET @property_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[property] ([tenant_id], [name], [currency]) VALUES (@tenant_b, N'TEST Propiedad B', 'USD');
    SET @property_b = SCOPE_IDENTITY();

    INSERT INTO [ops].[unit] ([tenant_id], [property_id], [name]) VALUES (@tenant_a, @property_a, N'TEST Unidad A');
    SET @unit_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[unit] ([tenant_id], [property_id], [name]) VALUES (@tenant_b, @property_b, N'TEST Unidad B');
    SET @unit_b = SCOPE_IDENTITY();

    INSERT INTO [ops].[import_mapping] ([tenant_id], [source_system_code], [name]) VALUES (@tenant_a, 'airbnb', N'TEST mapeo A');
    SET @mapping = SCOPE_IDENTITY();
    INSERT INTO [ops].[mapping_version] ([tenant_id], [import_mapping_id], [version_number], [source_id_column], [column_map])
    VALUES (@tenant_a, @mapping, 1, N'Codigo', N'{}');
    SET @mv_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[import_mapping] ([tenant_id], [source_system_code], [name]) VALUES (@tenant_b, 'booking', N'TEST mapeo B');
    SET @mapping = SCOPE_IDENTITY();
    INSERT INTO [ops].[mapping_version] ([tenant_id], [import_mapping_id], [version_number], [source_id_column], [column_map])
    VALUES (@tenant_b, @mapping, 1, N'Numero', N'{}');
    SET @mv_b = SCOPE_IDENTITY();

    INSERT INTO [ops].[upload_batch] ([tenant_id], [source_system_code], [mapping_version_id], [uploaded_by_user_account_id], [file_name], [blob_path], [file_hash])
    VALUES (@tenant_a, 'airbnb', @mv_a, @user_a, N'a.csv', N'test/a.csv', HASHBYTES('SHA2_256', N'a'));
    SET @upload_a = SCOPE_IDENTITY();
    INSERT INTO [ops].[upload_batch] ([tenant_id], [source_system_code], [mapping_version_id], [uploaded_by_user_account_id], [file_name], [blob_path], [file_hash])
    VALUES (@tenant_b, 'booking', @mv_b, @user_b, N'b.csv', N'test/b.csv', HASHBYTES('SHA2_256', N'b'));
    SET @upload_b = SCOPE_IDENTITY();

    EXEC [test_util].[add_reservation] @tenant_a, @property_a, @unit_a, @upload_a, N'TEST-A-1', '2030-01-10', '2030-01-12', 'confirmed', @reservation_a OUTPUT;
    EXEC [test_util].[add_reservation] @tenant_b, @property_b, @unit_b, @upload_b, N'TEST-B-1', '2030-01-10', '2030-01-12', 'confirmed', @reservation_b OUTPUT;
END;
GO

/*
  Crea una carga en estado 'validating' (como la dejaria la API despues de llenar staging).
  El usuario debe ser miembro del tenant (lo son los que crea create_two_tenants).
*/
CREATE OR ALTER PROCEDURE [test_util].[create_upload]
    @tenant_id INT, @user_id INT, @source_system_code VARCHAR(30),
    @upload_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO [ops].[upload_batch] ([tenant_id], [source_system_code], [uploaded_by_user_account_id], [file_name], [blob_path], [file_hash], [status_code])
    VALUES (@tenant_id, @source_system_code, @user_id, N'test.csv', N'test/test.csv', HASHBYTES('SHA2_256', CAST(NEWID() AS NVARCHAR(36))), 'validating');
    SET @upload_id = SCOPE_IDENTITY();
END;
GO

/*
  Agrega una fila de staging a una carga. La huella se calcula con todos los valores de la fila,
  asi dos filas iguales tienen la misma huella (como hara el lector .NET).
*/
CREATE OR ALTER PROCEDURE [test_util].[add_staging_row]
    @tenant_id INT, @upload_id INT, @row INT,
    @source_reservation_id NVARCHAR(100), @unit_ref NVARCHAR(200),
    @status_code VARCHAR(30), @check_in DATE, @check_out DATE,
    @currency CHAR(3) = 'ARS',
    @lodging DECIMAL(19, 4) = NULL, @tax DECIMAL(19, 4) = NULL, @commission DECIMAL(19, 4) = NULL, @total DECIMAL(19, 4) = NULL,
    @nightly BIT = 0,
    @booked_at DATETIME2(3) = NULL,
    @source_system_code VARCHAR(30) = 'airbnb',
    @country CHAR(2) = NULL, @adults TINYINT = NULL, @children TINYINT = NULL, @age_band VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO [staging].[reservation]
        ([tenant_id], [upload_id], [source_row_number], [row_hash], [source_system_code], [source_reservation_id], [source_unit_ref],
         [status_code], [booked_at_source], [check_in], [check_out], [currency], [total_amount], [lodging_amount], [tax_amount], [commission_amount],
         [nightly_rate_provided], [guest_country_code], [adults], [children], [age_band_code])
    VALUES
        (@tenant_id, @upload_id, @row,
         HASHBYTES('SHA2_256', CONCAT_WS(N'|', @source_system_code, @source_reservation_id, @unit_ref, @status_code, @check_in, @check_out, @currency,
                                         @lodging, @tax, @commission, @total, @nightly, @booked_at, @country, @adults, @children, @age_band)),
         @source_system_code, @source_reservation_id, @unit_ref,
         @status_code, @booked_at, @check_in, @check_out, @currency, @total, @lodging, @tax, @commission,
         @nightly, @country, @adults, @children, @age_band);
END;
GO

/*
  Ejecuta SQL como app_job con el tenant fijado (como el job en produccion) y limpia el contexto.
  Opcionalmente fija test_fail_import para simular un fallo de la importacion.
*/
CREATE OR ALTER PROCEDURE [test_util].[run_as_job]
    @tenant_id INT,
    @sql NVARCHAR(MAX),
    @error_message NVARCHAR(4000) = NULL OUTPUT,
    @fail_import BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC [test_util].[create_role_users];
    EXEC [test_util].[set_context] @tenant_id = @tenant_id;
    IF @fail_import = 1 EXEC sys.sp_set_session_context @key = N'test_fail_import', @value = 1;
    EXEC [test_util].[run_as] 'test_job', @sql, NULL, NULL, @error_message OUTPUT;
    EXEC sys.sp_set_session_context @key = N'test_fail_import', @value = NULL;
    EXEC [test_util].[set_context];
END;
GO

/* Valida e importa una carga como app_job con fecha fija; falla el test si algun paso falla. */
CREATE OR ALTER PROCEDURE [test_util].[validate_and_import]
    @tenant_id INT, @upload_id INT, @as_of_utc DATETIME2(3)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @err NVARCHAR(4000);
    DECLARE @sql NVARCHAR(MAX) = CONCAT(
        N'EXEC analytics.usp_upload_validate @upload_id = ', @upload_id, N'; ',
        N'IF (SELECT status_code FROM ops.upload_batch WHERE upload_id = ', @upload_id, N') = ''ready_to_import'' ',
        N'EXEC analytics.usp_upload_import @upload_id = ', @upload_id, N', @as_of_utc = ''', CONVERT(VARCHAR(23), @as_of_utc, 126), N''';');
    EXEC [test_util].[run_as_job] @tenant_id, @sql, @err OUTPUT;
    IF @err IS NOT NULL EXEC tSQLt.Fail N'validate_and_import: ', @err;
END;
GO

CREATE OR ALTER PROCEDURE [test_util].[add_reservation]
    @tenant_id INT, @property_id INT, @unit_id INT, @upload_id INT,
    @source_reservation_id NVARCHAR(100), @check_in DATE, @check_out DATE, @status_code VARCHAR(30),
    @reservation_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO [analytics].[reservation]
        ([tenant_id], [property_id], [unit_id], [source_system_code], [source_reservation_id], [row_hash],
         [check_in], [check_out], [currency], [source_status_code], [effective_status_code], [effective_status_origin],
         [last_upload_id], [last_source_row_number])
    VALUES
        (@tenant_id, @property_id, @unit_id, 'airbnb', @source_reservation_id, HASHBYTES('SHA2_256', @source_reservation_id),
         @check_in, @check_out, 'ARS', @status_code, @status_code, 'file', @upload_id, 1);
    SET @reservation_id = SCOPE_IDENTITY();
END;
GO
