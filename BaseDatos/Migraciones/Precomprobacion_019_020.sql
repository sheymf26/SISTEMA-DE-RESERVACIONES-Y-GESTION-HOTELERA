-- SOLO lectura. Correrlo en HotelDB (Hetzner) ANTES de 019 y 020. No modifica nada.
-- Cada fila trae Resultado = OK, AVISO o DETENER. Con un DETENER no se aplica ninguna migración.
SET NOCOUNT ON;
DECLARE @r TABLE (Orden INT IDENTITY, Comprobacion NVARCHAR(120), Valor NVARCHAR(400), Resultado VARCHAR(8));
DECLARE @v INT = (SELECT MAX(Version) FROM dbo.VersionEsquema);

INSERT @r VALUES (N'Base', DB_NAME(), IIF(DB_NAME() = N'HotelDB', 'OK', 'DETENER'));
INSERT @r VALUES (N'Motor', CONCAT(CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)), N' · ', CAST(SERVERPROPERTY('Edition') AS NVARCHAR(60))),
                  IIF(CAST(PARSENAME(CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(30)), 4) AS INT) >= 16, 'OK', 'AVISO'));
INSERT @r SELECT N'Nivel de compatibilidad', CAST(compatibility_level AS NVARCHAR(10)), IIF(compatibility_level >= 130, 'OK', 'DETENER')
          FROM sys.databases WHERE name = DB_NAME();
INSERT @r SELECT N'Intercalación de la base / servidor', CONCAT(collation_name, N' / ', CAST(SERVERPROPERTY('Collation') AS NVARCHAR(128))), 'OK'
          FROM sys.databases WHERE name = DB_NAME();
INSERT @r SELECT N'Contención', containment_desc, 'OK' FROM sys.databases WHERE name = DB_NAME();
INSERT @r VALUES (N'Versión de esquema actual', CAST(@v AS NVARCHAR(10)), CASE WHEN @v = 18 THEN 'OK' WHEN @v IN (19, 20) THEN 'AVISO' ELSE 'DETENER' END);
INSERT @r VALUES (N'Historial 013–018 completo', CAST((SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 18) AS NVARCHAR(10)),
                  IIF((SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 18) = 6, 'OK', 'DETENER'));
INSERT @r VALUES (N'Tablas / procedimientos (esperado 82 / 178 en 18)',
                  CONCAT((SELECT COUNT(*) FROM sys.tables), N' / ', (SELECT COUNT(*) FROM sys.procedures)),
                  IIF(@v <> 18 OR ((SELECT COUNT(*) FROM sys.tables) = 82 AND (SELECT COUNT(*) FROM sys.procedures) = 178), 'OK', 'AVISO'));
INSERT @r VALUES (N'Habitaciones', CAST((SELECT COUNT(*) FROM hab.Habitacion) AS NVARCHAR(10)), IIF((SELECT COUNT(*) FROM hab.Habitacion) = 240, 'OK', 'AVISO'));
-- Precondiciones propias de 019
INSERT @r VALUES (N'019: objetos de 012 requeridos',
                  IIF(OBJECT_ID('hab.TarjetaHabitacion','U') IS NULL OR OBJECT_ID('hab.EstanciaParqueo','U') IS NULL
                      OR OBJECT_ID('hab.fn_NormalizarPlaca','FN') IS NULL OR OBJECT_ID('dbo.fn_AhoraCostaRica','FN') IS NULL, N'faltan', N'presentes'),
                  IIF(OBJECT_ID('hab.TarjetaHabitacion','U') IS NULL OR OBJECT_ID('hab.EstanciaParqueo','U') IS NULL
                      OR OBJECT_ID('hab.fn_NormalizarPlaca','FN') IS NULL OR OBJECT_ID('dbo.fn_AhoraCostaRica','FN') IS NULL, 'DETENER', 'OK'));
INSERT @r VALUES (N'019: tarjetas con prefijo APP-', CAST((SELECT COUNT(*) FROM hab.TarjetaHabitacion WHERE CodigoTarjeta LIKE 'APP-%') AS NVARCHAR(10)),
                  IIF(@v >= 19 OR NOT EXISTS (SELECT 1 FROM hab.TarjetaHabitacion WHERE CodigoTarjeta LIKE 'APP-%'), 'OK', 'DETENER'));
INSERT @r VALUES (N'019: tabla hab.VehiculoReserva', IIF(OBJECT_ID('hab.VehiculoReserva','U') IS NULL, N'no existe', N'existe'),
                  IIF(@v >= 19 OR OBJECT_ID('hab.VehiculoReserva','U') IS NULL, 'OK', 'DETENER'));
-- Lo que 020 corrige en el esquema heredado (se espera FALTA antes de 020)
INSERT @r SELECT N'020: CK_FD_Tipo admite CARGO_SERVICIO', IIF(definition LIKE '%CARGO_SERVICIO%', N'sí', N'no (020 lo corrige)'), 'OK'
          FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('fac.FacturaDetalle') AND name = 'CK_FD_Tipo';
INSERT @r VALUES (N'020: restricciones que redefine', CAST((SELECT COUNT(*) FROM sys.check_constraints
                  WHERE name IN ('CK_ColaCorreo_Tipo','CK_PreferenciaNotificacion_Tipo')) AS NVARCHAR(10)),
                  IIF((SELECT COUNT(*) FROM sys.check_constraints WHERE name IN ('CK_ColaCorreo_Tipo','CK_PreferenciaNotificacion_Tipo')) = 2, 'OK', 'DETENER'));
-- Funciones del motor que usan los procedimientos
INSERT @r VALUES (N'FORMAT es-CR (montos en correos)', ISNULL(FORMAT(1234567.5, 'N2', 'es-CR'), N'NULL'),
                  IIF(FORMAT(1234567.5, 'N2', 'es-CR') IS NULL, 'DETENER', 'OK'));
INSERT @r VALUES (N'Zona horaria de Costa Rica', CONVERT(NVARCHAR(30), SYSUTCDATETIME() AT TIME ZONE 'UTC' AT TIME ZONE 'Central America Standard Time', 120), 'OK');
-- Seguridad y operación
INSERT @r VALUES (N'Rol rol_api', IIF(DATABASE_PRINCIPAL_ID('rol_api') IS NULL, N'no existe', N'existe'), IIF(DATABASE_PRINCIPAL_ID('rol_api') IS NULL, 'DETENER', 'OK'));
INSERT @r SELECT N'Miembros de rol_api', ISNULL(STRING_AGG(m.name, N', '), N'(ninguno)'), IIF(COUNT(*) = 0, 'AVISO', 'OK')
          FROM sys.database_role_members rm JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
          WHERE rm.role_principal_id = DATABASE_PRINCIPAL_ID('rol_api');
INSERT @r SELECT N'Llaves foráneas deshabilitadas o no confiables', CAST(COUNT(*) AS NVARCHAR(10)), IIF(COUNT(*) = 0, 'OK', 'AVISO')
          FROM sys.foreign_keys WHERE is_disabled = 1 OR is_not_trusted = 1;
INSERT @r SELECT N'Tamaño de datos (MB; Express 2025 admite 50 GB)', CAST(CAST(SUM(size) * 8 / 1024.0 AS DECIMAL(12,1)) AS NVARCHAR(20)),
          IIF(SUM(size) * 8 / 1024.0 < 40000, 'OK', 'AVISO') FROM sys.database_files WHERE type = 0;
INSERT @r VALUES (N'Último respaldo completo (msdb)', ISNULL(CONVERT(NVARCHAR(30), (SELECT MAX(backup_finish_date) FROM msdb.dbo.backupset
                  WHERE database_name = DB_NAME() AND type = 'D'), 120), N'sin registro'),
                  IIF((SELECT MAX(backup_finish_date) FROM msdb.dbo.backupset WHERE database_name = DB_NAME() AND type = 'D') > DATEADD(HOUR, -2, GETDATE()), 'OK', 'DETENER'));
INSERT @r SELECT N'Otras sesiones en HotelDB (API detenida = 0)', CAST(COUNT(*) AS NVARCHAR(10)), IIF(COUNT(*) = 0, 'OK', 'AVISO')
          FROM sys.dm_exec_sessions WHERE database_id = DB_ID() AND session_id <> @@SPID AND is_user_process = 1;

SELECT Orden, Comprobacion, Valor, Resultado FROM @r ORDER BY Orden;
SELECT IIF(EXISTS (SELECT 1 FROM @r WHERE Resultado = 'DETENER'), 'NO APLICAR: revisar las filas DETENER', 'Se puede continuar con 019') Conclusion;
