/*
  Registra cada transicion de estado de una carga (spec import-tracking:
  "Transiciones de estado auditadas"). El actor es el usuario de la sesion
  (SESSION_CONTEXT('user_id')) o "system" si no hay usuario.
*/
CREATE TRIGGER [ops].[tr_upload_batch_status_history]
ON [ops].[upload_batch]
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @actor_user_account_id INT = CAST(SESSION_CONTEXT(N'user_id') AS INT);

    INSERT INTO [ops].[upload_status_history]
        ([tenant_id], [upload_id], [from_status_code], [to_status_code], [actor_kind], [actor_user_account_id])
    SELECT
        i.[tenant_id],
        i.[upload_id],
        d.[status_code],
        i.[status_code],
        CASE WHEN @actor_user_account_id IS NULL THEN 'system' ELSE 'user' END,
        @actor_user_account_id
    FROM inserted AS i
    LEFT JOIN deleted AS d ON d.[upload_id] = i.[upload_id]
    WHERE d.[upload_id] IS NULL
       OR d.[status_code] <> i.[status_code];
END;
GO
