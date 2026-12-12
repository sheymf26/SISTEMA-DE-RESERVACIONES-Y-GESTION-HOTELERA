/* Comprobación previa a 012 en Azure SQL. SOLO LECTURA: no crea, modifica ni borra nada.
   Ejecutar en SSMS conectado a HotelDB con la cuenta administrativa (no con la cuenta de la API).
   Devuelve 6 resultados; cada fila dice OK, REVISAR o DETENER. Copiar todos los resultados (o guardarlos con
   "Resultados en archivo") para revisarlos antes de autorizar la migración. */
SET NOCOUNT ON;

-- 1. Destino de la conexión y quién la usa
SELECT 'Servidor' AS Dato, CAST(@@SERVERNAME AS NVARCHAR(200)) AS Valor
UNION ALL SELECT 'Base de datos', DB_NAME()
UNION ALL SELECT 'Motor (5 = Azure SQL Database)', CAST(SERVERPROPERTY('EngineEdition') AS NVARCHAR(10))
UNION ALL SELECT 'Edición', CAST(DATABASEPROPERTYEX(DB_NAME(), 'Edition') AS NVARCHAR(60))
UNION ALL SELECT 'Objetivo de servicio', CAST(DATABASEPROPERTYEX(DB_NAME(), 'ServiceObjective') AS NVARCHAR(60))
UNION ALL SELECT 'Nivel de compatibilidad', CAST((SELECT compatibility_level FROM sys.databases WHERE name = DB_NAME()) AS NVARCHAR(10))
UNION ALL SELECT 'Usuario conectado', USER_NAME()
UNION ALL SELECT 'Es db_owner', CAST(IS_ROLEMEMBER('db_owner') AS NVARCHAR(5))
UNION ALL SELECT 'Hora UTC de la comprobación', CONVERT(NVARCHAR(30), SYSUTCDATETIME(), 120);

-- 2. Estado de versiones y requisitos
SELECT Comprobacion, Resultado FROM (
    SELECT 1 AS N, 'Conectado a HotelDB' AS Comprobacion, IIF(DB_NAME() = N'HotelDB', 'OK', 'DETENER') AS Resultado
    UNION ALL SELECT 2, 'Es Azure SQL Database', IIF(SERVERPROPERTY('EngineEdition') = 5, 'OK', 'DETENER')
    UNION ALL SELECT 3, 'Cuenta administrativa (db_owner)', IIF(IS_ROLEMEMBER('db_owner') = 1, 'OK', 'DETENER')
    UNION ALL SELECT 4, 'Compatibilidad >= 140 (STRING_AGG, JSON)',
              IIF((SELECT compatibility_level FROM sys.databases WHERE name = DB_NAME()) >= 140, 'OK', 'DETENER')
    UNION ALL SELECT 5, 'Existe dbo.VersionEsquema', IIF(OBJECT_ID('dbo.VersionEsquema', 'U') IS NOT NULL, 'OK', 'DETENER')
    UNION ALL SELECT 6, 'Versión 10 registrada', IIF(EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 10), 'OK', 'DETENER')
    UNION ALL SELECT 7, 'Versión 11 registrada', IIF(EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 11), 'OK', 'REVISAR')
    UNION ALL SELECT 8, 'Versión 12 NO registrada', IIF(NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12), 'OK', 'DETENER')
    UNION ALL SELECT 9, 'Existe dbo.Persona', IIF(OBJECT_ID('dbo.Persona', 'U') IS NOT NULL, 'OK', 'DETENER')
    UNION ALL SELECT 10, 'Existe el rol de base rol_api', IIF(DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL, 'OK', 'REVISAR')
    UNION ALL SELECT 11, 'Habitaciones registradas = 240', IIF((SELECT COUNT(*) FROM hab.Habitacion) = 240, 'OK', 'REVISAR')
    UNION ALL SELECT 12, 'CK_ColaCorreo_Estado: ningún correo con un estado que 012 no admite',
              IIF(NOT EXISTS (SELECT 1 FROM dbo.ColaCorreo WHERE Estado NOT IN ('PENDIENTE','ENVIADO','ERROR','OMITIDO')), 'OK', 'DETENER')
    UNION ALL SELECT 13, 'Sin otra transacción de actualización abierta (applock libre)',
              IIF(APPLOCK_TEST('public', N'HotelDB.Actualizaciones', 'Exclusive', 'Session') = 1, 'OK', 'REVISAR')
) x ORDER BY N;

-- 3. Rastros de una 012 parcial: todo debe decir "No existe" (si algo existe, NO ejecutar 012 completa)
SELECT v.Objeto, IIF(v.Existe = 1, 'EXISTE (DETENER)', 'No existe') AS Resultado
FROM (VALUES
    ('Esquema adm', IIF(SCHEMA_ID('adm') IS NOT NULL, 1, 0)),
    ('hab.EspacioParqueo', IIF(OBJECT_ID('hab.EspacioParqueo') IS NOT NULL, 1, 0)),
    ('hab.EstanciaParqueo', IIF(OBJECT_ID('hab.EstanciaParqueo') IS NOT NULL, 1, 0)),
    ('hab.IncidenteParqueo', IIF(OBJECT_ID('hab.IncidenteParqueo') IS NOT NULL, 1, 0)),
    ('hab.Limpieza', IIF(OBJECT_ID('hab.Limpieza') IS NOT NULL, 1, 0)),
    ('hab.SolicitudMantenimiento', IIF(OBJECT_ID('hab.SolicitudMantenimiento') IS NOT NULL, 1, 0)),
    ('hab.NotaMantenimiento', IIF(OBJECT_ID('hab.NotaMantenimiento') IS NOT NULL, 1, 0)),
    ('coc.PreparacionBar', IIF(OBJECT_ID('coc.PreparacionBar') IS NOT NULL, 1, 0)),
    ('res.Cotizacion', IIF(OBJECT_ID('res.Cotizacion') IS NOT NULL, 1, 0)),
    ('res.CotizacionHabitacion', IIF(OBJECT_ID('res.CotizacionHabitacion') IS NOT NULL, 1, 0)),
    ('res.CotizacionServicio', IIF(OBJECT_ID('res.CotizacionServicio') IS NOT NULL, 1, 0)),
    ('Columna dbo.Parametro.Categoria', IIF(COL_LENGTH('dbo.Parametro', 'Categoria') IS NOT NULL, 1, 0)),
    ('Columna dbo.Parametro.Sensible', IIF(COL_LENGTH('dbo.Parametro', 'Sensible') IS NOT NULL, 1, 0)),
    ('Columna coc.CategoriaMenu.Area', IIF(COL_LENGTH('coc.CategoriaMenu', 'Area') IS NOT NULL, 1, 0)),
    ('Columna coc.Pedido.Destino', IIF(COL_LENGTH('coc.Pedido', 'Destino') IS NOT NULL, 1, 0)),
    ('Columna coc.Pedido.Ubicacion', IIF(COL_LENGTH('coc.Pedido', 'Ubicacion') IS NOT NULL, 1, 0)),
    ('Trigger rh.trg_Empleado_Salario', IIF(OBJECT_ID('rh.trg_Empleado_Salario') IS NOT NULL, 1, 0)),
    ('Trigger dbo.trg_ColaCorreo_Preferencias', IIF(OBJECT_ID('dbo.trg_ColaCorreo_Preferencias') IS NOT NULL, 1, 0)),
    ('Parámetro @SoloBar en coc.sp_CrearPedido',
        IIF(EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('coc.sp_CrearPedido') AND name = '@SoloBar'), 1, 0)),
    ('Parámetro @IdSolicitudAprobacion en res.sp_CancelarReserva',
        IIF(EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('res.sp_CancelarReserva') AND name = '@IdSolicitudAprobacion'), 1, 0)),
    ('Módulos nuevos en seg.Modulo', IIF(EXISTS (SELECT 1 FROM seg.Modulo WHERE Codigo IN
        ('PARQUEO','LIMPIEZA','MANTENIMIENTO','COCTELERIA','APROBACIONES','CONFIGURACION','COTIZACIONES')), 1, 0)),
    ('Roles nuevos en seg.Rol', IIF(EXISTS (SELECT 1 FROM seg.Rol WHERE Codigo IN ('PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')), 1, 0))
) v(Objeto, Existe);

-- 4. Objetos existentes de los que depende 012: todos deben decir OK
SELECT v.Objeto, IIF(OBJECT_ID(v.Objeto) IS NOT NULL, 'OK', 'FALTA (DETENER)') AS Resultado
FROM (VALUES ('coc.CategoriaMenu'), ('coc.Pedido'), ('coc.PedidoDetalle'), ('coc.ProductoMenu'), ('coc.trg_PedidoDetalle_Validar'),
             ('coc.vw_SeguimientoPedido'), ('dbo.ColaCorreo'), ('dbo.fn_Param'), ('dbo.Parametro'), ('dbo.Persona'),
             ('dbo.TransicionEstado'), ('fac.Factura'), ('fac.sp_FacturarPenalizacion'), ('hab.Edificio'), ('hab.fn_CotizarHospedaje'),
             ('hab.Habitacion'), ('hab.Piso'), ('hab.TipoHabitacion'), ('res.Abono'), ('res.Cancelacion'), ('res.Cliente'),
             ('res.Descuento'), ('res.fn_CalculoCancelacion'), ('res.fn_DescuentoAplicable'), ('res.fn_HabitacionDisponible'),
             ('res.fn_MontoDescuento'), ('res.Pago'), ('res.Reserva'), ('res.ReservaHabitacion'), ('res.sp_AplicarDescuento'),
             ('res.sp_CrearReserva'), ('res.sp_ValidarFechasReserva'), ('rh.Empleado'), ('rh.Puesto'), ('seg.fn_TienePermiso'),
             ('seg.Modulo'), ('seg.Rol'), ('seg.RolModulo'), ('seg.sp_ExigirPermiso'), ('seg.Usuario'), ('seg.UsuarioRol'),
             ('coc.sp_CrearPedido'), ('res.sp_CancelarReserva'), ('res.sp_RegistrarPago'), ('hab.sp_CambiarEstadoHabitacion')) v(Objeto)
UNION ALL SELECT 'Columna rh.Puesto.IdRol', IIF(COL_LENGTH('rh.Puesto', 'IdRol') IS NOT NULL, 'OK', 'FALTA (DETENER)')
UNION ALL SELECT 'Columna rh.Empleado.MontoSalario', IIF(COL_LENGTH('rh.Empleado', 'MontoSalario') IS NOT NULL, 'OK', 'FALTA (DETENER)')
UNION ALL SELECT 'Columna seg.Rol.NivelAutoridad', IIF(COL_LENGTH('seg.Rol', 'NivelAutoridad') IS NOT NULL, 'OK', 'FALTA (DETENER)');

-- 5. Procedimientos que 012 amplía y triggers existentes en las tablas que reciben triggers nuevos.
--    La huella se compara con la de la base de referencia donde se probó 012 (columna Esperada).
SELECT v.Objeto,
       CONVERT(VARCHAR(64), HASHBYTES('SHA2_256', CAST(REPLACE(REPLACE(LTRIM(RTRIM(OBJECT_DEFINITION(OBJECT_ID(v.Objeto)))),
               CHAR(13), ''), CHAR(9), ' ') AS NVARCHAR(MAX))), 2) AS HuellaActual,
       v.Esperada,
       IIF(CONVERT(VARCHAR(64), HASHBYTES('SHA2_256', CAST(REPLACE(REPLACE(LTRIM(RTRIM(OBJECT_DEFINITION(OBJECT_ID(v.Objeto)))),
               CHAR(13), ''), CHAR(9), ' ') AS NVARCHAR(MAX))), 2) = v.Esperada, 'OK', 'REVISAR (comparar definición)') AS Resultado
FROM (VALUES
    ('coc.sp_CrearPedido', 'EB1CC0738E9A39678E8CF2CFB4FAEF0B83D48F1DC06E2DFEB09B2C860B8261BC'),
    ('res.sp_CancelarReserva', 'EE1B2738371D12CF21A53C4101379A9EC827E311FBAB7D7D98FB37A614E6CF38'),
    ('res.sp_RegistrarPago', 'BC53000B98DBB6B6DB0A00BB9CCBC0387D83969505F8BD31166095235FF4FE69'),
    ('hab.sp_CambiarEstadoHabitacion', '4FD91495400B822FE0BBDE52D48BD0421E029D6BB363B1C8556EFF3B1E406946')) v(Objeto, Esperada);

SELECT OBJECT_SCHEMA_NAME(t.parent_id) + '.' + OBJECT_NAME(t.parent_id) AS Tabla, t.name AS TriggerExistente,
       t.is_disabled AS Desactivado
FROM sys.triggers t
WHERE t.parent_id IN (OBJECT_ID('rh.Empleado'), OBJECT_ID('dbo.ColaCorreo'), OBJECT_ID('hab.Habitacion'),
                      OBJECT_ID('coc.Pedido'), OBJECT_ID('dbo.Parametro'), OBJECT_ID('seg.RolModulo'), OBJECT_ID('rh.Puesto'));

-- 6. Datos a conservar (guardar estos números: deben ser iguales después de 012)
SELECT 'Antes de 012' AS Momento,
       (SELECT COUNT(*) FROM hab.Habitacion) AS Habitaciones, (SELECT COUNT(*) FROM res.Reserva) AS Reservas,
       (SELECT COUNT(*) FROM res.Pago) AS Pagos, (SELECT COUNT(*) FROM fac.Factura) AS Facturas,
       (SELECT COUNT(*) FROM rh.Empleado) AS Empleados, (SELECT COUNT(*) FROM seg.Usuario) AS Usuarios,
       (SELECT COUNT(*) FROM seg.UsuarioRol) AS UsuarioRoles, (SELECT COUNT(*) FROM coc.Pedido) AS Pedidos,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdTipoHabitacion, PrecioNoche, PrecioPersonaExtra)) FROM hab.TipoHabitacion) AS HuellaTarifas,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdEmpleado, TipoSalario, MontoSalario)) FROM rh.Empleado) AS HuellaSalarios,
       (SELECT CHECKSUM_AGG(CHECKSUM(Clave, Valor)) FROM dbo.Parametro) AS HuellaParametros,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdProducto, Precio)) FROM coc.ProductoMenu) AS HuellaPrecios;
SELECT Version, Nombre, FechaAplicacion FROM dbo.VersionEsquema ORDER BY Version;
