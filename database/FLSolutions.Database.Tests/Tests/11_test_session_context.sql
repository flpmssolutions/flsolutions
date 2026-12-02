/*
  Spec: tenant-isolation - "El tenant de la sesion no se puede cambiar".
  Esta clase fija SESSION_CONTEXT en solo lectura, lo que no se puede deshacer en la misma
  conexion: Run-Tests.ps1 la ejecuta en una conexion propia y al final.
*/
EXEC tSQLt.NewTestClass 'test_session_context';
GO

CREATE PROCEDURE [test_session_context].[test el tenant fijado en solo lectura no se puede cambiar]
AS
BEGIN
    DECLARE @errno INT;
    EXEC sys.sp_set_session_context @key = N'tenant_id', @value = 1001, @read_only = 1;

    BEGIN TRY
        EXEC sys.sp_set_session_context @key = N'tenant_id', @value = 2002;
    END TRY
    BEGIN CATCH
        SET @errno = ERROR_NUMBER();
    END CATCH;

    IF @errno IS NULL EXEC tSQLt.Fail N'Cambiar el tenant debio fallar';
    DECLARE @current INT = CAST(SESSION_CONTEXT(N'tenant_id') AS INT);
    EXEC tSQLt.AssertEquals 1001, @current, N'La sesion debe seguir en el tenant original';
END;
GO
