/*
  Una version de mapeo es inmutable: para cambiar un mapeo se crea una version nueva
  (spec import-tracking: "Mapeo versionado con ID de origen obligatorio").

  INSTEAD OF: la modificacion nunca se aplica. Se usa RAISERROR con XACT_ABORT OFF para
  que el error termine solo la instruccion y no condene la transaccion del llamador.
*/
CREATE TRIGGER [ops].[tr_mapping_version_immutable]
ON [ops].[mapping_version]
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;
    IF EXISTS (SELECT 1 FROM deleted)
        RAISERROR (N'Las versiones de mapeo son inmutables: cree una version nueva en lugar de modificar o borrar una existente.', 16, 1);
END;
GO
