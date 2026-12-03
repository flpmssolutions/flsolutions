/*
  La auditoria de plataforma solo admite filas nuevas: ni el rol de administracion ni el dueño de la base
  pueden modificar o borrar un evento (portal-admin, D8).

  INSTEAD OF + RAISERROR con XACT_ABORT OFF, como el resto de los triggers que rechazan cambios.
*/
CREATE TRIGGER [ops].[tr_platform_audit_event_append_only]
ON [ops].[platform_audit_event]
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;
    IF EXISTS (SELECT 1 FROM deleted)
        RAISERROR (N'La auditoria de plataforma no se puede modificar ni borrar.', 16, 1);
END;
GO
