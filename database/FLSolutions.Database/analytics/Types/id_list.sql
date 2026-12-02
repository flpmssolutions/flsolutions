-- Lista de IDs para pasar conjuntos de reservas o unidades entre procedimientos internos.
CREATE TYPE [analytics].[id_list] AS TABLE
(
    [id] INT NOT NULL PRIMARY KEY
);
GO
