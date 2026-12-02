/*
  Catalogos del sistema. Idempotente: inserta los codigos faltantes y actualiza nombres
  y atributos. Nunca borra codigos (pueden estar en uso).
*/
SET NOCOUNT ON;

MERGE [ops].[upload_status] AS t
USING (VALUES
    ('pending',                 N'Pendiente',                    'processing',   1, 0),
    ('received',                N'Recibida',                     'processing',   2, 0),
    ('analyzing',               N'Analizando',                   'processing',   3, 0),
    ('requires_mapping',        N'Requiere mapeo',               'needs_review', 4, 0),
    ('requires_confirmation',   N'Requiere confirmación',        'needs_review', 5, 0),
    ('validating',              N'Validando',                    'processing',   6, 0),
    ('ready_to_import',         N'Lista para importar',          'processing',   7, 0),
    ('processing',              N'Procesando',                   'processing',   8, 0),
    ('completed_with_warnings', N'Completada con observaciones', 'completed',    9, 1),
    ('completed',               N'Completada',                   'completed',   10, 1),
    ('failed',                  N'Fallida',                      'with_errors', 11, 1),
    ('cancelled',               N'Cancelada',                    'cancelled',   12, 1)
) AS s ([status_code], [name], [ui_group], [sort_order], [is_terminal])
ON t.[status_code] = s.[status_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[ui_group] = s.[ui_group], t.[sort_order] = s.[sort_order], t.[is_terminal] = s.[is_terminal]
WHEN NOT MATCHED BY TARGET THEN INSERT ([status_code], [name], [ui_group], [sort_order], [is_terminal])
    VALUES (s.[status_code], s.[name], s.[ui_group], s.[sort_order], s.[is_terminal]);

MERGE [ops].[upload_error_code] AS t
USING (VALUES
    ('missing_source_id',      N'Sin ID de origen',        N'El mapeo no tiene una columna de ID de reserva de origen. Sin ese dato no podemos evitar duplicados.', N'Indicá qué columna del archivo contiene el número o código de reserva.', 1),
    ('invalid_file',           N'Archivo inválido',        N'El archivo no se pudo leer o no tiene un formato soportado.', N'Exportá el archivo nuevamente en formato CSV o XLSX.', 1),
    ('missing_required_value', N'Dato obligatorio vacío',  N'Falta un dato obligatorio en la fila.', N'Completá el dato en el archivo de origen y volvé a subirlo.', 0),
    ('invalid_date',           N'Fecha inválida',          N'La fecha no se pudo interpretar.', N'Revisá el formato de fecha (por ejemplo DD/MM/AAAA).', 0),
    ('invalid_date_range',     N'Fechas inconsistentes',   N'La fecha de salida no es posterior a la de entrada.', N'Revisá las fechas de check-in y check-out.', 0),
    ('invalid_amount',         N'Importe inválido',        N'El importe no se pudo interpretar como número.', N'Revisá separadores decimales y símbolos de moneda.', 0),
    ('invalid_currency',       N'Moneda inválida',         N'La moneda no es un código reconocido.', N'Usá códigos de moneda como ARS o USD.', 0),
    ('unknown_unit',           N'Unidad desconocida',      N'La unidad o anuncio no coincide con ninguna unidad configurada.', N'Configurá la unidad en el portal o corregí el nombre en el archivo.', 0),
    ('unknown_status',         N'Estado desconocido',      N'El estado de la reserva no se pudo traducir.', N'Avisanos para agregar ese estado al lector de esta fuente.', 0),
    ('duplicate_row',          N'Fila duplicada',          N'La fila repite una reserva ya presente en el mismo archivo.', NULL, 0),
    ('missing_fx_rate',        N'Sin cotización',          N'No hay una cotización cargada para convertir la moneda de la reserva a la moneda de la propiedad.', N'Avisanos para cargar la cotización y volvé a subir el archivo.', 0),
    ('processing_error',       N'Error de procesamiento',  N'Ocurrió un error inesperado al procesar la carga. No se guardó ningún cambio.', N'Volvé a intentarlo más tarde; si se repite, contactá a soporte.', 1)
) AS s ([error_code], [name], [default_message], [suggested_action], [is_upload_level])
ON t.[error_code] = s.[error_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[default_message] = s.[default_message], t.[suggested_action] = s.[suggested_action], t.[is_upload_level] = s.[is_upload_level]
WHEN NOT MATCHED BY TARGET THEN INSERT ([error_code], [name], [default_message], [suggested_action], [is_upload_level])
    VALUES (s.[error_code], s.[name], s.[default_message], s.[suggested_action], s.[is_upload_level]);

MERGE [ops].[source_system] AS t
USING (VALUES
    ('airbnb',      N'Airbnb',           'channel'),
    ('booking',     N'Booking.com',      'channel'),
    ('arion',       N'Arion (PMS)',      'pms'),
    ('opera',       N'Opera (PMS)',      'pms'),
    ('spreadsheet', N'Planilla propia',  'spreadsheet'),
    ('other',       N'Otra fuente',      'other')
) AS s ([source_system_code], [name], [source_kind])
ON t.[source_system_code] = s.[source_system_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[source_kind] = s.[source_kind]
WHEN NOT MATCHED BY TARGET THEN INSERT ([source_system_code], [name], [source_kind])
    VALUES (s.[source_system_code], s.[name], s.[source_kind]);

MERGE [ops].[membership_role] AS t
USING (VALUES
    ('admin',  N'Administrador'),
    ('member', N'Miembro')
) AS s ([role_code], [name])
ON t.[role_code] = s.[role_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name]
WHEN NOT MATCHED BY TARGET THEN INSERT ([role_code], [name]) VALUES (s.[role_code], s.[name]);

MERGE [ops].[subscription_status] AS t
USING (VALUES
    ('trial',     N'En prueba',  0),
    ('active',    N'Activa',     0),
    ('suspended', N'Suspendida', 1)
) AS s ([status_code], [name], [is_read_only])
ON t.[status_code] = s.[status_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[is_read_only] = s.[is_read_only]
WHEN NOT MATCHED BY TARGET THEN INSERT ([status_code], [name], [is_read_only]) VALUES (s.[status_code], s.[name], s.[is_read_only]);

MERGE [analytics].[reservation_status] AS t
USING (VALUES
    ('confirmed', N'Confirmada', 1, 0),
    ('in_house',  N'In-House',   2, 0),
    ('completed', N'Completada', 3, 1),
    ('cancelled', N'Cancelada',  4, 1),
    ('no_show',   N'No-show',    5, 1)
) AS s ([status_code], [name], [sort_order], [is_terminal])
ON t.[status_code] = s.[status_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[sort_order] = s.[sort_order], t.[is_terminal] = s.[is_terminal]
WHEN NOT MATCHED BY TARGET THEN INSERT ([status_code], [name], [sort_order], [is_terminal])
    VALUES (s.[status_code], s.[name], s.[sort_order], s.[is_terminal]);

MERGE [analytics].[availability_status] AS t
USING (VALUES
    ('available',         N'Disponible',                1),
    ('occupied',          N'Ocupada',                   2),
    ('owner_block',       N'Bloqueada por propietario', 3),
    ('maintenance_block', N'En mantenimiento',          4),
    ('out_of_service',    N'Fuera de servicio',         5)
) AS s ([status_code], [name], [sort_order])
ON t.[status_code] = s.[status_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[sort_order] = s.[sort_order]
WHEN NOT MATCHED BY TARGET THEN INSERT ([status_code], [name], [sort_order]) VALUES (s.[status_code], s.[name], s.[sort_order]);

MERGE [analytics].[fx_rate_type] AS t
USING (VALUES
    ('official', N'Oficial'),
    ('mep',      N'MEP'),
    ('other',    N'Otra')
) AS s ([rate_type_code], [name])
ON t.[rate_type_code] = s.[rate_type_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name]
WHEN NOT MATCHED BY TARGET THEN INSERT ([rate_type_code], [name]) VALUES (s.[rate_type_code], s.[name]);

MERGE [analytics].[age_band] AS t
USING (VALUES
    ('0-17',  N'0 a 17',    0,   17, 1),
    ('18-24', N'18 a 24',  18,   24, 2),
    ('25-34', N'25 a 34',  25,   34, 3),
    ('35-44', N'35 a 44',  35,   44, 4),
    ('45-54', N'45 a 54',  45,   54, 5),
    ('55-64', N'55 a 64',  55,   64, 6),
    ('65+',   N'65 o más', 65, NULL, 7)
) AS s ([age_band_code], [name], [min_age], [max_age], [sort_order])
ON t.[age_band_code] = s.[age_band_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name], t.[min_age] = s.[min_age], t.[max_age] = s.[max_age], t.[sort_order] = s.[sort_order]
WHEN NOT MATCHED BY TARGET THEN INSERT ([age_band_code], [name], [min_age], [max_age], [sort_order])
    VALUES (s.[age_band_code], s.[name], s.[min_age], s.[max_age], s.[sort_order]);

MERGE [analytics].[country] AS t
USING (VALUES
    ('AR', N'Argentina'), ('BR', N'Brasil'), ('UY', N'Uruguay'), ('CL', N'Chile'), ('PY', N'Paraguay'),
    ('BO', N'Bolivia'), ('PE', N'Perú'), ('CO', N'Colombia'), ('EC', N'Ecuador'), ('VE', N'Venezuela'),
    ('MX', N'México'), ('US', N'Estados Unidos'), ('CA', N'Canadá'), ('CR', N'Costa Rica'), ('PA', N'Panamá'),
    ('CU', N'Cuba'), ('DO', N'República Dominicana'), ('GT', N'Guatemala'), ('ES', N'España'), ('PT', N'Portugal'),
    ('FR', N'Francia'), ('IT', N'Italia'), ('DE', N'Alemania'), ('GB', N'Reino Unido'), ('IE', N'Irlanda'),
    ('NL', N'Países Bajos'), ('BE', N'Bélgica'), ('CH', N'Suiza'), ('AT', N'Austria'), ('SE', N'Suecia'),
    ('NO', N'Noruega'), ('DK', N'Dinamarca'), ('FI', N'Finlandia'), ('PL', N'Polonia'), ('CZ', N'Chequia'),
    ('GR', N'Grecia'), ('RU', N'Rusia'), ('UA', N'Ucrania'), ('TR', N'Turquía'), ('IL', N'Israel'),
    ('CN', N'China'), ('JP', N'Japón'), ('KR', N'Corea del Sur'), ('IN', N'India'), ('AU', N'Australia'),
    ('NZ', N'Nueva Zelanda'), ('ZA', N'Sudáfrica'), ('AE', N'Emiratos Árabes Unidos'), ('SG', N'Singapur'), ('TH', N'Tailandia')
) AS s ([country_code], [name])
ON t.[country_code] = s.[country_code]
WHEN MATCHED THEN UPDATE SET t.[name] = s.[name]
WHEN NOT MATCHED BY TARGET THEN INSERT ([country_code], [name]) VALUES (s.[country_code], s.[name]);

-- Parametros de plataforma: solo se insertan si faltan (no se pisa un valor ajustado a mano).
MERGE [ops].[platform_setting] AS t
USING (VALUES
    ('guest_min_group_size', N'5', N'Umbral mínimo de agregación: Power BI no muestra grupos de huéspedes con menos reservas que este valor.'),
    ('powerbi_report_url', N'', N'URL del reporte en Power BI Service que abre el botón "Ver mi tablero completo". Vacío = botón deshabilitado.'),
    ('alert_days_without_upload', N'7', N'Alerta del inicio: días sin cargas a partir de los cuales se avisa al cliente.'),
    ('alert_estimated_nights_pct', N'30', N'Alerta del inicio: porcentaje de noches del mes con montos estimados a partir del cual se avisa.'),
    ('alert_unit_idle_days', N'60', N'Alerta del inicio: días sin reservas de una unidad activa a partir de los cuales se avisa.')
) AS s ([setting_key], [setting_value], [description])
ON t.[setting_key] = s.[setting_key]
WHEN MATCHED THEN UPDATE SET t.[description] = s.[description]
WHEN NOT MATCHED BY TARGET THEN INSERT ([setting_key], [setting_value], [description])
    VALUES (s.[setting_key], s.[setting_value], s.[description]);
GO
