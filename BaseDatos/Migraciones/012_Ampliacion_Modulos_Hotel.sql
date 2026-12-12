/* 012 — Ampliación de módulos: Parqueo, Limpieza, Mantenimiento, Coctelería, Aprobaciones,
   Configuración general y Cotizaciones.

   Requisitos: dbo.VersionEsquema con la versión 10 (instalación local: script + 001 + 008 + 009 + 010)
   o con 10 y 11 (Azure). Las definiciones que se reemplazan (coc.sp_CrearPedido, res.sp_CancelarReserva,
   res.sp_RegistrarPago, hab.sp_CambiarEstadoHabitacion) son idénticas en HotelDB_Proyecto.sql y en 011.

   Intercalación: en Azure la base usa SQL_Latin1_General_CP1_CI_AS por defecto, pero todas las columnas
   son Modern_Spanish_CI_AS. Por eso cada columna de texto nueva (tablas, variables tabla, STRING_SPLIT y
   columnas calculadas) declara COLLATE Modern_Spanish_CI_AS; sin eso hay conflictos de intercalación.
   La variable @Calc de res.sp_CancelarReserva conserva el COLLATE que ya tenía Azure.

   Qué hace (todo aditivo):
   - Esquema nuevo adm (aprobaciones y configuración) y 12 tablas nuevas.
   - Columnas nuevas con valor por defecto en dbo.Parametro, coc.CategoriaMenu y coc.Pedido.
   - Módulos, roles y permisos nuevos (no cambia los permisos ya existentes).
   - Procedimientos nuevos y 4 procedimientos existentes ampliados con parámetros OPCIONALES:
     las llamadas actuales del backend siguen funcionando igual.
   - Trigger nuevo que exige la aprobación del Jefe General para cambiar salarios; las tarifas > 15 % y las
     devoluciones excepcionales se controlan en sus procedimientos.
   No elimina tablas ni filas, no cambia valores de parámetros, precios, salarios ni registros financieros,
   no toca usuarios, contraseñas ni las 240 habitaciones.

   Ejecución (una sola vez, con una identidad administrativa, NO con la cuenta de la API):
     sqlcmd -S <servidor> -d HotelDB <autenticación> -b -I -f 65001 -i BaseDatos/Migraciones/012_Ampliacion_Modulos_Hotel.sql
   -b detiene el script en el primer error. Todo corre en UNA transacción: si algo falla no queda nada a medias.
   Si la versión 12 ya está registrada, el script no ejecuta nada (SET NOEXEC).
   Verificación posterior: BaseDatos/Migraciones/Verificar_012.sql (solo lectura).
   Recuperación: ver BaseDatos/Migraciones/README_012.md (reversión y restauración a un punto en el tiempo). */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO
IF OBJECT_ID('dbo.VersionEsquema', 'U') IS NULL
    THROW 51200, N'Falta dbo.VersionEsquema: esta base no tiene el control de versiones esperado.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12)
BEGIN
    PRINT N'La versión 12 ya está aplicada: no se ejecuta nada.';
    SET NOEXEC ON;
END
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 10)
    THROW 51201, N'Aplique primero la actualización 010 (o 011 en Azure).', 1;
IF OBJECT_ID('dbo.Persona', 'U') IS NULL
    THROW 51202, N'Esta actualización requiere el esquema con dbo.Persona.', 1;
IF DB_NAME() NOT LIKE N'HotelDB%'
    THROW 51203, N'Base de datos no reconocida.', 1;
BEGIN TRAN;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
                                  @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51204, N'Otra actualización está en curso.', 1;
-- Fotografía de control: al final se comprueba que no cambió ningún conteo de datos existentes
IF OBJECT_ID('tempdb..#Control012') IS NOT NULL DROP TABLE #Control012;
SELECT (SELECT COUNT(*) FROM hab.Habitacion) AS Habitaciones, (SELECT COUNT(*) FROM res.Reserva) AS Reservas,
       (SELECT COUNT(*) FROM res.Pago) AS Pagos, (SELECT COUNT(*) FROM fac.Factura) AS Facturas,
       (SELECT COUNT(*) FROM rh.Empleado) AS Empleados, (SELECT COUNT(*) FROM seg.Usuario) AS Usuarios,
       (SELECT COUNT(*) FROM seg.UsuarioRol) AS UsuarioRoles, (SELECT COUNT(*) FROM coc.Pedido) AS Pedidos,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdTipoHabitacion, PrecioNoche, PrecioPersonaExtra)) FROM hab.TipoHabitacion) AS HuellaTarifas,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdEmpleado, TipoSalario, MontoSalario)) FROM rh.Empleado) AS HuellaSalarios,
       (SELECT CHECKSUM_AGG(CHECKSUM(Clave, Valor)) FROM dbo.Parametro) AS HuellaParametros,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdProducto, Precio)) FROM coc.ProductoMenu) AS HuellaPrecios
INTO #Control012;
IF OBJECT_ID('tempdb..#Parametros012') IS NOT NULL DROP TABLE #Parametros012;
SELECT Clave INTO #Parametros012 FROM dbo.Parametro;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   1. ESQUEMA adm Y FUNCIONES DE APOYO
   ===================================================================================== */
IF SCHEMA_ID('adm') IS NULL EXEC (N'CREATE SCHEMA adm');  -- aprobaciones y configuración general
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Hora local de Costa Rica (Azure SQL trabaja en UTC). Solo se usa para comparar horarios de servicio
CREATE OR ALTER FUNCTION dbo.fn_AhoraCostaRica() RETURNS DATETIME2(0)
AS
BEGIN
    RETURN CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'Central America Standard Time' AS DATETIME2(0));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Jefe General = algún rol activo con NivelAutoridad >= 100 (hoy solo JEFE)
CREATE OR ALTER FUNCTION adm.fn_EsJefe(@IdUsuario INT) RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1 FROM seg.Usuario u
               JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario
               JOIN seg.Rol r ON r.IdRol = ur.IdRol AND r.Activo = 1
               WHERE u.IdUsuario = @IdUsuario AND u.Activo = 1 AND r.NivelAutoridad >= 100)
        RETURN 1;
    RETURN 0;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   2. PARÁMETROS: categoría, sensibilidad y rangos (los valores actuales NO cambian)
   ===================================================================================== */
IF COL_LENGTH('dbo.Parametro', 'Categoria') IS NULL
    ALTER TABLE dbo.Parametro ADD
        Categoria   VARCHAR(20) COLLATE Modern_Spanish_CI_AS   NULL,
        Sensible    BIT           NOT NULL CONSTRAINT DF_Parametro_Sensible DEFAULT 0,
        ValorMinimo DECIMAL(18,4) NULL,
        ValorMaximo DECIMAL(18,4) NULL;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('dbo.CK_Parametro_Categoria', 'C') IS NULL
    ALTER TABLE dbo.Parametro ADD
        CONSTRAINT CK_Parametro_Categoria CHECK (Categoria IS NULL OR Categoria IN
            ('RESERVAS','ABONOS','IMPUESTOS','SEGURIDAD','COCINA','PLANILLA','CORREO','APROBACIONES','COTIZACIONES')),
        CONSTRAINT CK_Parametro_Rango CHECK (ValorMinimo IS NULL OR ValorMaximo IS NULL OR ValorMinimo <= ValorMaximo);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Parámetros nuevos (solo si faltan)
INSERT dbo.Parametro(Clave, Valor, Descripcion)
SELECT v.Clave, v.Valor, v.Descripcion
FROM (VALUES ('PCT_CAMBIO_TARIFA_APROBACION', 15, '% de cambio de una tarifa o precio a partir del cual se requiere aprobación del Jefe General'),
             ('DIAS_VIGENCIA_COTIZACION',      7, 'Días de vigencia de una cotización (nunca más allá de la fecha de entrada)')) v(Clave, Valor, Descripcion)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Parametro p WHERE p.Clave = v.Clave);

-- Metadatos para Configuración general: categoría, si el cambio requiere aprobación y rango permitido
UPDATE p SET Categoria = m.Categoria, Sensible = m.Sensible, ValorMinimo = m.Minimo, ValorMaximo = m.Maximo
FROM dbo.Parametro p
JOIN (VALUES
    ('MIN_NOCHES_RESERVA',              'RESERVAS',     0,    1,   30),
    ('DIAS_MAX_ANTICIPACION_RESERVA',   'RESERVAS',     0,    1,  730),
    ('MIN_EXPIRA_PENDIENTE',            'RESERVAS',     0,    5, 1440),
    ('SEG_ESPERA_DISPONIBILIDAD',       'RESERVAS',     0,    1,   60),
    ('HORA_CHECKIN',                    'RESERVAS',     0,    0,   23),
    ('HORA_CHECKOUT',                   'RESERVAS',     0,    0,   23),
    ('ESTADIAS_CLIENTE_FRECUENTE',      'RESERVAS',     1,    1,  100),
    ('PCT_DESC_PENALIZACION_FRECUENTE', 'RESERVAS',     1,    0,  100),
    ('PCT_PENALIZACION_NO_SHOW',        'RESERVAS',     1,    0,  100),
    ('PCT_ANTICIPO',                    'ABONOS',       1,    0,  100),
    ('CANTIDAD_MAX_ABONOS',             'ABONOS',       1,    1,   12),
    ('PCT_ABONO_MINIMO',                'ABONOS',       1,    0,  100),
    ('DIAS_MIN_ENTRE_ABONOS',           'ABONOS',       0,    0,   60),
    ('DIAS_LIMITE_SALDO',               'ABONOS',       1,    0,   60),
    ('PCT_IVA',                         'IMPUESTOS',    1,    0,  100),
    ('PCT_SERVICIO',                    'IMPUESTOS',    1,    0,  100),
    ('MAX_INTENTOS_LOGIN',              'SEGURIDAD',    1,    3,   20),
    ('MIN_BLOQUEO_LOGIN',               'SEGURIDAD',    1,    1, 1440),
    ('MAX_INTENTOS_IP',                 'SEGURIDAD',    1,    5,  200),
    ('MIN_VENTANA_INTENTOS_IP',         'SEGURIDAD',    1,    1, 1440),
    ('DIAS_VIGENCIA_REFRESH_TOKEN',     'SEGURIDAD',    1,    1,   30),
    ('MIN_VIGENCIA_RECUPERACION',       'SEGURIDAD',    1,    5,  1440),
    ('MAX_RECUPERACIONES_HORA',         'SEGURIDAD',    1,    1,   20),
    ('MIN_EMPAQUE',                     'COCINA',       0,    0,  120),
    ('MIN_ENTREGA',                     'COCINA',       0,    0,  120),
    ('MIN_POR_PEDIDO_EN_COLA',          'COCINA',       0,    0,   60),
    ('PCT_CCSS_OBRERO',                 'PLANILLA',     1,    0,  100),
    ('FACTOR_HORA_EXTRA',               'PLANILLA',     1,    1,    5),
    ('HORAS_MES_SALARIO',               'PLANILLA',     1,   1,   400),
    ('MAX_INTENTOS_CORREO',             'CORREO',       0,    1,   10),
    ('PCT_CAMBIO_TARIFA_APROBACION',    'APROBACIONES', 1,    1,  100),
    ('DIAS_VIGENCIA_COTIZACION',        'COTIZACIONES', 0,    1,   90)
) m(Clave, Categoria, Sensible, Minimo, Maximo) ON m.Clave = p.Clave
WHERE p.Categoria IS NULL;
-- Un parámetro desconocido se trata como sensible: su cambio pasa por el Jefe General
UPDATE dbo.Parametro SET Sensible = 1 WHERE Categoria IS NULL AND Sensible = 0;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- ¿El cambio de precio supera el porcentaje permitido? (de 0 a un valor positivo también requiere aprobación)
CREATE OR ALTER FUNCTION adm.fn_RequiereAprobacionPrecio(@Anterior DECIMAL(12,2), @Nuevo DECIMAL(12,2)) RETURNS BIT
AS
BEGIN
    DECLARE @Pct DECIMAL(18,4) = ISNULL(dbo.fn_Param('PCT_CAMBIO_TARIFA_APROBACION'), 15);
    IF @Anterior IS NULL OR @Nuevo IS NULL OR @Anterior = @Nuevo RETURN 0;
    IF @Anterior = 0 RETURN 1;
    RETURN IIF(ABS(@Nuevo - @Anterior) * 100 > @Anterior * @Pct, 1, 0);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   3. CONFIGURACIÓN GENERAL: datos del hotel, horarios y preferencias de notificación
   ===================================================================================== */
IF OBJECT_ID('adm.InformacionHotel', 'U') IS NULL
    CREATE TABLE adm.InformacionHotel(
        IdInformacion     TINYINT NOT NULL CONSTRAINT PK_InformacionHotel PRIMARY KEY
                          CONSTRAINT DF_InformacionHotel_Id DEFAULT 1 CONSTRAINT CK_InformacionHotel_Unica CHECK (IdInformacion = 1),
        NombreHotel       VARCHAR(100) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Telefono          VARCHAR(20) COLLATE Modern_Spanish_CI_AS  NULL,
        Correo            VARCHAR(150) COLLATE Modern_Spanish_CI_AS NULL CONSTRAINT CK_InformacionHotel_Correo CHECK (Correo IS NULL OR Correo LIKE '%_@_%._%'),
        Direccion         VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        LogoArchivo       VARCHAR(100) COLLATE Modern_Spanish_CI_AS NULL,          -- nombre del archivo en el almacén de la API (nunca una ruta del cliente)
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_InformacionHotel_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_InformacionHotel_Usuario REFERENCES seg.Usuario(IdUsuario),
        RowVer            ROWVERSION);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Sin fila (o Activo = 0) el servicio no tiene restricción de horario. Cierre < apertura = cruza la medianoche
IF OBJECT_ID('adm.HorarioServicio', 'U') IS NULL
    CREATE TABLE adm.HorarioServicio(
        IdHorario         INT IDENTITY(1,1) CONSTRAINT PK_HorarioServicio PRIMARY KEY,
        Servicio          VARCHAR(20) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT UQ_HorarioServicio UNIQUE
                          CONSTRAINT CK_HorarioServicio_Servicio CHECK (Servicio IN
                              ('RESTAURANTE','COCTELERIA','SERVICIO_HABITACION','PISCINA','PARQUEO','RECEPCION')),
        HoraApertura      TIME(0) NOT NULL,
        HoraCierre        TIME(0) NOT NULL,
        Activo            BIT NOT NULL CONSTRAINT DF_HorarioServicio_Activo DEFAULT 1,
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_HorarioServicio_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_HorarioServicio_Usuario REFERENCES seg.Usuario(IdUsuario),
        CONSTRAINT CK_HorarioServicio_Horas CHECK (HoraApertura <> HoraCierre));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tipos de correo que el hotel decidió no enviar (los de seguridad y facturación no se pueden apagar)
IF OBJECT_ID('adm.PreferenciaNotificacion', 'U') IS NULL
    CREATE TABLE adm.PreferenciaNotificacion(
        Tipo              VARCHAR(30) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT PK_PreferenciaNotificacion PRIMARY KEY
                          CONSTRAINT CK_PreferenciaNotificacion_Tipo CHECK (Tipo IN
                              ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO')),
        Activa            BIT NOT NULL,
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_PreferenciaNotificacion_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_PreferenciaNotificacion_Usuario REFERENCES seg.Usuario(IdUsuario));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Correos de un tipo desactivado quedan registrados como OMITIDO (no se envían ni se pierden)
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_ColaCorreo_Estado' AND definition LIKE '%OMITIDO%')
BEGIN
    IF OBJECT_ID('dbo.CK_ColaCorreo_Estado', 'C') IS NOT NULL ALTER TABLE dbo.ColaCorreo DROP CONSTRAINT CK_ColaCorreo_Estado;
    ALTER TABLE dbo.ColaCorreo WITH CHECK ADD CONSTRAINT CK_ColaCorreo_Estado CHECK (Estado IN ('PENDIENTE','ENVIADO','ERROR','OMITIDO'));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER dbo.trg_ColaCorreo_Preferencias ON dbo.ColaCorreo AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE c SET Estado = 'OMITIDO', UltimoError = 'Tipo de correo desactivado en Configuración general'
    FROM dbo.ColaCorreo c
    JOIN inserted i ON i.IdCorreo = c.IdCorreo
    JOIN adm.PreferenciaNotificacion p ON p.Tipo = i.Tipo AND p.Activa = 0
    WHERE c.Estado = 'PENDIENTE';
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- ¿El servicio está abierto ahora (hora de Costa Rica)? Sin horario configurado siempre lo está
CREATE OR ALTER FUNCTION adm.fn_ServicioAbierto(@Servicio VARCHAR(20)) RETURNS BIT
AS
BEGIN
    DECLARE @Ahora TIME(0) = CAST(dbo.fn_AhoraCostaRica() AS TIME(0)), @Abre TIME(0), @Cierra TIME(0);
    SELECT @Abre = HoraApertura, @Cierra = HoraCierre FROM adm.HorarioServicio WHERE Servicio = @Servicio AND Activo = 1;
    IF @Abre IS NULL RETURN 1;
    IF @Abre < @Cierra RETURN IIF(@Ahora >= @Abre AND @Ahora < @Cierra, 1, 0);
    RETURN IIF(@Ahora >= @Abre OR @Ahora < @Cierra, 1, 0);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   4. MÓDULOS, ROLES Y PERMISOS NUEVOS (no se modifica ninguna fila existente de seg.RolModulo)
   ===================================================================================== */
INSERT seg.Modulo(Codigo, Nombre)
SELECT v.Codigo, v.Nombre
FROM (VALUES ('PARQUEO', 'Parqueo'), ('LIMPIEZA', 'Limpieza'), ('MANTENIMIENTO', 'Mantenimiento'),
             ('COCTELERIA', 'Coctelería'), ('APROBACIONES', 'Aprobaciones'),
             ('CONFIGURACION', 'Configuración general'), ('COTIZACIONES', 'Cotizaciones')) v(Codigo, Nombre)
WHERE NOT EXISTS (SELECT 1 FROM seg.Modulo m WHERE m.Codigo = v.Codigo);

-- seg.Rol puede no tener Ambito en bases antiguas (igual que en 005)
DECLARE @roles TABLE (Codigo VARCHAR(30) COLLATE Modern_Spanish_CI_AS, Nombre VARCHAR(60) COLLATE Modern_Spanish_CI_AS);
INSERT @roles VALUES ('PARQUEO', 'Encargado de parqueo'), ('CAMARISTA', 'Camarista'),
                     ('MANTENIMIENTO', 'Mantenimiento'), ('BARTENDER', 'Bartender');
DECLARE @c VARCHAR(30), @n VARCHAR(60), @sql NVARCHAR(500);
DECLARE r CURSOR LOCAL FAST_FORWARD FOR SELECT Codigo, Nombre FROM @roles r WHERE NOT EXISTS (SELECT 1 FROM seg.Rol x WHERE x.Codigo = r.Codigo);
OPEN r;
FETCH NEXT FROM r INTO @c, @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = IIF(COL_LENGTH('seg.Rol', 'Ambito') IS NOT NULL,
                   N'INSERT seg.Rol(Codigo, Nombre, Ambito, NivelAutoridad) VALUES (@c, @n, ''SISTEMA'', 0)',
                   N'INSERT seg.Rol(Codigo, Nombre, NivelAutoridad) VALUES (@c, @n, 0)');
    EXEC sys.sp_executesql @sql, N'@c VARCHAR(30), @n VARCHAR(60)', @c, @n;
    FETCH NEXT FROM r INTO @c, @n;
END
CLOSE r; DEALLOCATE r;

-- Ver, Crear, Editar (operar), Anular (configurar/autorizar)
INSERT seg.RolModulo(IdRol, IdModulo, PuedeVer, PuedeCrear, PuedeEditar, PuedeAnular)
SELECT r.IdRol, m.IdModulo, v.V, v.C, v.E, v.A
FROM (VALUES
    ('JEFE','PARQUEO',1,1,1,1), ('JEFE','LIMPIEZA',1,1,1,1), ('JEFE','MANTENIMIENTO',1,1,1,1), ('JEFE','COCTELERIA',1,1,1,1),
    ('JEFE','APROBACIONES',1,1,1,1), ('JEFE','CONFIGURACION',1,1,1,1), ('JEFE','COTIZACIONES',1,1,1,1),
    ('ADMIN','PARQUEO',1,1,1,1), ('ADMIN','LIMPIEZA',1,1,1,1), ('ADMIN','MANTENIMIENTO',1,1,1,1), ('ADMIN','COCTELERIA',1,1,1,1),
    ('ADMIN','APROBACIONES',1,1,0,0), ('ADMIN','CONFIGURACION',1,0,1,0), ('ADMIN','COTIZACIONES',1,1,1,1),
    ('RECEPCIONISTA','PARQUEO',1,0,0,0), ('RECEPCIONISTA','LIMPIEZA',1,0,0,0), ('RECEPCIONISTA','MANTENIMIENTO',1,1,0,0),
    ('RECEPCIONISTA','COTIZACIONES',1,1,1,0),
    ('PARQUEO','PARQUEO',1,1,1,0),
    ('CAMARISTA','LIMPIEZA',1,0,1,0), ('CAMARISTA','MANTENIMIENTO',1,1,0,0),
    ('MANTENIMIENTO','MANTENIMIENTO',1,1,1,0),
    ('BARTENDER','COCTELERIA',1,0,1,0),
    ('MESERO','COCTELERIA',1,1,0,0)
) v(Rol, Modulo, V, C, E, A)
JOIN seg.Rol r ON r.Codigo = v.Rol
JOIN seg.Modulo m ON m.Codigo = v.Modulo
WHERE NOT EXISTS (SELECT 1 FROM seg.RolModulo x WHERE x.IdRol = r.IdRol AND x.IdModulo = m.IdModulo);

-- Puestos: los que existían sin rol del sistema reciben el suyo; se agregan los que faltan
UPDATE p SET IdRol = r.IdRol
FROM rh.Puesto p JOIN seg.Rol r ON r.Codigo = CASE p.Nombre WHEN 'Camarista' THEN 'CAMARISTA' WHEN 'Mantenimiento' THEN 'MANTENIMIENTO' END
WHERE p.IdRol IS NULL;
INSERT rh.Puesto(Nombre, IdRol)
SELECT v.Nombre, r.IdRol
FROM (VALUES ('Encargado de parqueo', 'PARQUEO'), ('Bartender', 'BARTENDER')) v(Nombre, Rol)
JOIN seg.Rol r ON r.Codigo = v.Rol
WHERE NOT EXISTS (SELECT 1 FROM rh.Puesto p WHERE p.Nombre = v.Nombre);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   5. PARQUEO (esquema hab: instalaciones del hotel). El precio va incluido en la tarifa de la
   habitación: aquí no hay cobros. "Ocupado" se deduce de la estancia abierta; dos índices únicos
   filtrados impiden, aun con varios empleados a la vez, asignar un espacio ocupado o registrar dos
   veces el mismo vehículo
   ===================================================================================== */
IF OBJECT_ID('hab.EspacioParqueo', 'U') IS NULL
    CREATE TABLE hab.EspacioParqueo(
        IdEspacio     INT IDENTITY(1,1) CONSTRAINT PK_EspacioParqueo PRIMARY KEY,
        Codigo        VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT UQ_EspacioParqueo_Codigo UNIQUE,
        Zona          VARCHAR(40) COLLATE Modern_Spanish_CI_AS NULL,
        Tipo          VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_EspacioParqueo_Tipo DEFAULT 'GENERAL'
                      CONSTRAINT CK_EspacioParqueo_Tipo CHECK (Tipo IN ('GENERAL','MOTOCICLETA','PREFERENCIAL')),
        Activo        BIT NOT NULL CONSTRAINT DF_EspacioParqueo_Activo DEFAULT 1,
        FechaCreacion DATETIME2(0) NOT NULL CONSTRAINT DF_EspacioParqueo_Fecha DEFAULT SYSDATETIME(),
        RowVer        ROWVERSION,
        CONSTRAINT CK_EspacioParqueo_Codigo CHECK (LEN(Codigo) >= 1 AND Codigo NOT LIKE '%[^A-Z0-9-]%'));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.EstanciaParqueo', 'U') IS NULL
BEGIN
    CREATE TABLE hab.EstanciaParqueo(
        IdEstancia          INT IDENTITY(1,1) CONSTRAINT PK_EstanciaParqueo PRIMARY KEY,
        IdEspacio           INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Espacio REFERENCES hab.EspacioParqueo(IdEspacio),
        IdReserva           INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Reserva REFERENCES res.Reserva(IdReserva),
        Placa               VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL,
        TipoVehiculo        VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_EstanciaParqueo_TipoVehiculo
                            CHECK (TipoVehiculo IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')),
        Observaciones       VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        FechaEntrada        DATETIME2(0) NOT NULL CONSTRAINT DF_EstanciaParqueo_Entrada DEFAULT SYSDATETIME(),
        FechaSalida         DATETIME2(0) NULL,
        RegistradoPor       INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Registro REFERENCES seg.Usuario(IdUsuario),
        SalidaRegistradaPor INT NULL CONSTRAINT FK_EstanciaParqueo_Salida REFERENCES seg.Usuario(IdUsuario),
        RowVer              ROWVERSION,
        CONSTRAINT CK_EstanciaParqueo_Placa  CHECK (LEN(Placa) >= 2 AND Placa NOT LIKE '%[^A-Z0-9]%'),
        CONSTRAINT CK_EstanciaParqueo_Fechas CHECK (FechaSalida IS NULL OR FechaSalida >= FechaEntrada),
        CONSTRAINT CK_EstanciaParqueo_Salida CHECK ((FechaSalida IS NULL AND SalidaRegistradaPor IS NULL)
                                                 OR (FechaSalida IS NOT NULL AND SalidaRegistradaPor IS NOT NULL)));
    CREATE UNIQUE INDEX UX_EstanciaParqueo_EspacioOcupado ON hab.EstanciaParqueo(IdEspacio) WHERE FechaSalida IS NULL;
    CREATE UNIQUE INDEX UX_EstanciaParqueo_PlacaDentro ON hab.EstanciaParqueo(Placa) WHERE FechaSalida IS NULL;
    CREATE INDEX IX_EstanciaParqueo_Reserva ON hab.EstanciaParqueo(IdReserva);
    CREATE INDEX IX_EstanciaParqueo_Entrada ON hab.EstanciaParqueo(FechaEntrada);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.IncidenteParqueo', 'U') IS NULL
BEGIN
    CREATE TABLE hab.IncidenteParqueo(
        IdIncidente    INT IDENTITY(1,1) CONSTRAINT PK_IncidenteParqueo PRIMARY KEY,
        IdEspacio      INT NOT NULL CONSTRAINT FK_IncidenteParqueo_Espacio REFERENCES hab.EspacioParqueo(IdEspacio),
        IdEstancia     INT NULL CONSTRAINT FK_IncidenteParqueo_Estancia REFERENCES hab.EstanciaParqueo(IdEstancia),
        Tipo           VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_IncidenteParqueo_Tipo CHECK (Tipo IN ('DANO','ROBO','ACCIDENTE','OBSTRUCCION','OTRO')),
        Descripcion    VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        FechaIncidente DATETIME2(0) NOT NULL CONSTRAINT DF_IncidenteParqueo_Fecha DEFAULT SYSDATETIME(),
        RegistradoPor  INT NOT NULL CONSTRAINT FK_IncidenteParqueo_Usuario REFERENCES seg.Usuario(IdUsuario));
    CREATE INDEX IX_IncidenteParqueo_Fecha ON hab.IncidenteParqueo(FechaIncidente);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Placa normalizada: mayúsculas, sin espacios ni guiones (BCD-123 = bcd 123)
CREATE OR ALTER FUNCTION hab.fn_NormalizarPlaca(@Placa VARCHAR(20)) RETURNS VARCHAR(20)
AS
BEGIN
    RETURN UPPER(REPLACE(REPLACE(LTRIM(RTRIM(@Placa)), ' ', ''), '-', ''));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Espacios: crearlos y configurarlos es tarea administrativa (PARQUEO:A)
CREATE OR ALTER PROCEDURE hab.sp_GuardarEspacioParqueo
    @IdEspacio INT = NULL, @Codigo VARCHAR(10), @Zona VARCHAR(40) = NULL, @Tipo VARCHAR(12) = 'GENERAL',
    @Activo BIT = 1, @IdUsuario INT, @IdEspacioGuardado INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'A';
    SET @Codigo = UPPER(LTRIM(RTRIM(@Codigo)));
    SET @Zona = NULLIF(LTRIM(RTRIM(@Zona)), '');
    IF @Codigo IS NULL OR @Codigo = '' THROW 50207, N'Indique el código del espacio.', 1;
    BEGIN TRY
        BEGIN TRAN;
        IF @IdEspacio IS NULL
        BEGIN
            INSERT hab.EspacioParqueo(Codigo, Zona, Tipo, Activo) VALUES (@Codigo, @Zona, @Tipo, @Activo);
            SET @IdEspacioGuardado = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio)
                THROW 50200, N'El espacio de parqueo no existe.', 1;
            IF @Activo = 0 AND EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
                THROW 50203, N'El espacio está ocupado: registre la salida del vehículo antes de desactivarlo.', 1;
            IF @Tipo = 'MOTOCICLETA' AND EXISTS (SELECT 1 FROM hab.EstanciaParqueo
                                                 WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL AND TipoVehiculo <> 'MOTOCICLETA')
                THROW 50208, N'El vehículo estacionado no es una motocicleta.', 1;
            UPDATE hab.EspacioParqueo SET Codigo = @Codigo, Zona = @Zona, Tipo = @Tipo, Activo = @Activo WHERE IdEspacio = @IdEspacio;
            SET @IdEspacioGuardado = @IdEspacio;
        END
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Llega un huésped con vehículo: se asigna un espacio libre. La fecha y hora de entrada las pone la BD
CREATE OR ALTER PROCEDURE hab.sp_RegistrarEntradaParqueo
    @IdEspacio INT, @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12),
    @Observaciones VARCHAR(300) = NULL, @IdUsuario INT, @IdEstancia INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @EstadoReserva VARCHAR(12);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF adm.fn_ServicioAbierto('PARQUEO') = 0
        THROW 50210, N'El parqueo está fuera de su horario de funcionamiento.', 1;
    SELECT @EstadoReserva = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @EstadoReserva IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @EstadoReserva NOT IN ('CONFIRMADA','CHECKIN')
        THROW 50211, N'El parqueo es para huéspedes con una reservación confirmada o en estadía.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA'
            THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'Ese vehículo ya está registrado dentro del parqueo.', 1;
        INSERT hab.EstanciaParqueo(IdEspacio, IdReserva, Placa, TipoVehiculo, Observaciones, RegistradoPor)
        VALUES (@IdEspacio, @IdReserva, @Placa, @TipoVehiculo, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
        SET @IdEstancia = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Salida: el espacio queda libre en ese mismo momento
CREATE OR ALTER PROCEDURE hab.sp_RegistrarSalidaParqueo @IdEstancia INT, @Observaciones VARCHAR(300) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'E';
    SET @Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), '');
    UPDATE hab.EstanciaParqueo
    SET FechaSalida = SYSDATETIME(), SalidaRegistradaPor = @IdUsuario,
        Observaciones = LEFT(CASE WHEN @Observaciones IS NULL THEN Observaciones
                                  WHEN Observaciones IS NULL THEN @Observaciones
                                  ELSE CONCAT(Observaciones, ' | Salida: ', @Observaciones) END, 300)
    WHERE IdEstancia = @IdEstancia AND FechaSalida IS NULL;
    IF @@ROWCOUNT = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdEstancia = @IdEstancia)
            THROW 50206, N'La salida de ese vehículo ya fue registrada.', 1;
        THROW 50205, N'El registro de parqueo no existe.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Cambiar el vehículo de espacio sin registrar salida
CREATE OR ALTER PROCEDURE hab.sp_ReasignarEspacioParqueo @IdEstancia INT, @IdEspacioNuevo INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @TipoVehiculo VARCHAR(12), @Actual INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Actual = IdEspacio, @TipoVehiculo = TipoVehiculo
        FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEstancia = @IdEstancia AND FechaSalida IS NULL;
        IF @Actual IS NULL THROW 50205, N'El vehículo no está dentro del parqueo.', 1;
        IF @Actual = @IdEspacioNuevo THROW 50212, N'El vehículo ya está en ese espacio.', 1;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacioNuevo;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA' THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacioNuevo AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        UPDATE hab.EstanciaParqueo SET IdEspacio = @IdEspacioNuevo WHERE IdEstancia = @IdEstancia;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_ReportarIncidenteParqueo
    @IdEspacio INT = NULL, @IdEstancia INT = NULL, @Tipo VARCHAR(12), @Descripcion VARCHAR(500), @IdUsuario INT,
    @IdIncidente INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @EspacioEstancia INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    IF @Descripcion IS NULL THROW 50213, N'Describa el incidente.', 1;
    IF @IdEstancia IS NOT NULL
    BEGIN
        SELECT @EspacioEstancia = IdEspacio FROM hab.EstanciaParqueo WHERE IdEstancia = @IdEstancia;
        IF @EspacioEstancia IS NULL THROW 50205, N'El registro de parqueo no existe.', 1;
        IF @IdEspacio IS NOT NULL AND @IdEspacio <> @EspacioEstancia THROW 50214, N'El vehículo indicado no está en ese espacio.', 1;
        SET @IdEspacio = @EspacioEstancia;
    END
    IF @IdEspacio IS NULL OR NOT EXISTS (SELECT 1 FROM hab.EspacioParqueo WHERE IdEspacio = @IdEspacio)
        THROW 50200, N'El espacio de parqueo no existe.', 1;
    INSERT hab.IncidenteParqueo(IdEspacio, IdEstancia, Tipo, Descripcion, RegistradoPor)
    VALUES (@IdEspacio, @IdEstancia, @Tipo, @Descripcion, @IdUsuario);
    SET @IdIncidente = SCOPE_IDENTITY();
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelParqueo @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT COUNT(*) AS TotalEspacios,
           ISNULL(SUM(IIF(o.IdEstancia IS NOT NULL, 1, 0)), 0) AS Ocupados,
           ISNULL(SUM(IIF(o.IdEstancia IS NULL, 1, 0)), 0) AS Disponibles,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo WHERE FechaSalida IS NULL) AS VehiculosEstacionados,
           (SELECT COUNT(*) FROM hab.IncidenteParqueo WHERE FechaIncidente >= CAST(SYSDATETIME() AS DATE)) AS IncidentesHoy
    FROM hab.EspacioParqueo e
    OUTER APPLY (SELECT TOP (1) x.IdEstancia FROM hab.EstanciaParqueo x WHERE x.IdEspacio = e.IdEspacio AND x.FechaSalida IS NULL) o
    WHERE e.Activo = 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla principal: Espacio | Placa | Huésped | Habitación | Entrada | Estado
CREATE OR ALTER PROCEDURE hab.sp_ListarEspaciosParqueo @IdUsuario INT, @SoloDisponibles BIT = 0, @IncluirInactivos BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT e.IdEspacio, e.Codigo, e.Zona, e.Tipo, e.Activo,
           CASE WHEN e.Activo = 0 THEN 'INACTIVO' WHEN x.IdEstancia IS NOT NULL THEN 'OCUPADO' ELSE 'DISPONIBLE' END AS Estado,
           x.IdEstancia, x.Placa, x.TipoVehiculo, x.FechaEntrada, x.Observaciones,
           r.IdReserva, r.CodigoReserva, r.Estado AS EstadoReserva,
           IIF(pe.IdPersona IS NULL, NULL, CONCAT(pe.Nombre, ' ', pe.Apellidos)) AS Huesped, hb.Habitaciones
    FROM hab.EspacioParqueo e
    LEFT JOIN hab.EstanciaParqueo x ON x.IdEspacio = e.IdEspacio AND x.FechaSalida IS NULL
    LEFT JOIN res.Reserva r ON r.IdReserva = x.IdReserva
    LEFT JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado IN ('ACTIVA','FINALIZADA')) hb
    WHERE (@IncluirInactivos = 1 OR e.Activo = 1)
      AND (@SoloDisponibles = 0 OR (e.Activo = 1 AND x.IdEstancia IS NULL))
    ORDER BY e.Codigo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Historial de entradas y salidas (paginado)
CREATE OR ALTER PROCEDURE hab.sp_HistorialParqueo
    @IdUsuario INT, @Desde DATE = NULL, @Hasta DATE = NULL, @Placa VARCHAR(20) = NULL, @IdReserva INT = NULL,
    @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Placa = NULLIF(hab.fn_NormalizarPlaca(@Placa), '');
    SELECT COUNT(*) OVER () AS TotalFilas, x.IdEstancia, x.IdEspacio, e.Codigo AS Espacio, x.Placa, x.TipoVehiculo,
           x.FechaEntrada, x.FechaSalida, x.Observaciones, r.IdReserva, r.CodigoReserva,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped,
           CONCAT(pr.Nombre, ' ', pr.Apellidos) AS RegistradoPor,
           IIF(ps.IdPersona IS NULL, NULL, CONCAT(ps.Nombre, ' ', ps.Apellidos)) AS SalidaRegistradaPor
    FROM hab.EstanciaParqueo x
    JOIN hab.EspacioParqueo e ON e.IdEspacio = x.IdEspacio
    JOIN res.Reserva r ON r.IdReserva = x.IdReserva
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    JOIN dbo.Persona pr ON pr.IdPersona = x.RegistradoPor
    LEFT JOIN dbo.Persona ps ON ps.IdPersona = x.SalidaRegistradaPor
    WHERE (@Desde IS NULL OR x.FechaEntrada >= @Desde)
      AND (@Hasta IS NULL OR x.FechaEntrada < DATEADD(DAY, 1, @Hasta))
      AND (@Placa IS NULL OR x.Placa LIKE CONCAT('%', @Placa, '%'))
      AND (@IdReserva IS NULL OR x.IdReserva = @IdReserva)
    ORDER BY x.FechaEntrada DESC, x.IdEstancia DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_ListarIncidentesParqueo
    @IdUsuario INT, @Desde DATE = NULL, @Hasta DATE = NULL, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, i.IdIncidente, i.IdEspacio, e.Codigo AS Espacio, i.IdEstancia, x.Placa,
           i.Tipo, i.Descripcion, i.FechaIncidente, CONCAT(p.Nombre, ' ', p.Apellidos) AS RegistradoPor
    FROM hab.IncidenteParqueo i
    JOIN hab.EspacioParqueo e ON e.IdEspacio = i.IdEspacio
    LEFT JOIN hab.EstanciaParqueo x ON x.IdEstancia = i.IdEstancia
    JOIN dbo.Persona p ON p.IdPersona = i.RegistradoPor
    WHERE (@Desde IS NULL OR i.FechaIncidente >= @Desde)
      AND (@Hasta IS NULL OR i.FechaIncidente < DATEADD(DAY, 1, @Hasta))
    ORDER BY i.FechaIncidente DESC, i.IdIncidente DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Para el formulario: reservaciones confirmadas o en estadía (por código, nombre del huésped o habitación)
CREATE OR ALTER PROCEDURE hab.sp_BuscarReservasParqueo @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT TOP (30) r.IdReserva, r.CodigoReserva, r.Estado, r.FechaEntrada, r.FechaSalida,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, hb.Habitaciones,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo x WHERE x.IdReserva = r.IdReserva AND x.FechaSalida IS NULL) AS VehiculosDentro
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado = 'ACTIVA') hb
    WHERE r.Estado IN ('CONFIRMADA','CHECKIN')
      AND (@Texto IS NULL OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%')
           OR hb.Habitaciones LIKE CONCAT('%', @Texto, '%'))
    ORDER BY IIF(r.Estado = 'CHECKIN', 0, 1), r.FechaEntrada, r.IdReserva;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   6. MANTENIMIENTO: solicitudes con prioridad, técnico y bitácora de avances.
   MANTENIMIENTO = avería menor (la habitación se puede reservar a futuro, no entregar hoy);
   FUERA_SERVICIO = no se ofrece para reservar hasta que se autorice de nuevo (MANTENIMIENTO:A)
   ===================================================================================== */
IF OBJECT_ID('hab.SolicitudMantenimiento', 'U') IS NULL
BEGIN
    CREATE TABLE hab.SolicitudMantenimiento(
        IdSolicitud       INT IDENTITY(1,1) CONSTRAINT PK_SolicitudMantenimiento PRIMARY KEY,
        CodigoSolicitud   AS ('MAN-' + RIGHT('000000' + CAST(IdSolicitud AS VARCHAR(10)), 6)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        IdHabitacion      INT NULL CONSTRAINT FK_SolicitudMant_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
        Ubicacion         VARCHAR(100) COLLATE Modern_Spanish_CI_AS NULL,                -- áreas que no son habitaciones (piscina, lobby...)
        Descripcion       VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Prioridad         VARCHAR(8) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudMant_Prioridad DEFAULT 'MEDIA'
                          CONSTRAINT CK_SolicitudMant_Prioridad CHECK (Prioridad IN ('BAJA','MEDIA','ALTA','URGENTE')),
        Estado            VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudMant_Estado DEFAULT 'PENDIENTE'
                          CONSTRAINT CK_SolicitudMant_Estado CHECK (Estado IN ('PENDIENTE','EN_PROCESO','FINALIZADA','CANCELADA')),
        FueraDeServicio   BIT NOT NULL CONSTRAINT DF_SolicitudMant_FdS DEFAULT 0,
        IdTecnico         INT NULL CONSTRAINT FK_SolicitudMant_Tecnico REFERENCES rh.Empleado(IdEmpleado),
        IdSolicitudOrigen INT NULL CONSTRAINT FK_SolicitudMant_Origen REFERENCES hab.SolicitudMantenimiento(IdSolicitud),
        ReportadoPor      INT NOT NULL CONSTRAINT FK_SolicitudMant_Reporta REFERENCES seg.Usuario(IdUsuario),
        FechaReporte      DATETIME2(0) NOT NULL CONSTRAINT DF_SolicitudMant_Fecha DEFAULT SYSDATETIME(),
        FechaInicio       DATETIME2(0) NULL,
        FechaFin          DATETIME2(0) NULL,
        ResultadoFinal    VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        RowVer            ROWVERSION,
        CONSTRAINT CK_SolicitudMant_Lugar  CHECK (IdHabitacion IS NOT NULL OR Ubicacion IS NOT NULL),
        CONSTRAINT CK_SolicitudMant_FdS    CHECK (FueraDeServicio = 0 OR IdHabitacion IS NOT NULL),
        CONSTRAINT CK_SolicitudMant_Fechas CHECK ((Estado = 'PENDIENTE' AND FechaFin IS NULL)
                                               OR (Estado = 'EN_PROCESO' AND FechaInicio IS NOT NULL AND FechaFin IS NULL)
                                               OR (Estado IN ('FINALIZADA','CANCELADA') AND FechaFin IS NOT NULL)),
        CONSTRAINT CK_SolicitudMant_Final  CHECK (Estado <> 'FINALIZADA' OR ResultadoFinal IS NOT NULL));
    CREATE INDEX IX_SolicitudMant_Estado ON hab.SolicitudMantenimiento(Estado, Prioridad) INCLUDE (IdHabitacion);
    CREATE INDEX IX_SolicitudMant_Habitacion ON hab.SolicitudMantenimiento(IdHabitacion, Estado);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.NotaMantenimiento', 'U') IS NULL
BEGIN
    CREATE TABLE hab.NotaMantenimiento(
        IdNota      INT IDENTITY(1,1) CONSTRAINT PK_NotaMantenimiento PRIMARY KEY,
        IdSolicitud INT NOT NULL CONSTRAINT FK_NotaMant_Solicitud REFERENCES hab.SolicitudMantenimiento(IdSolicitud),
        Texto       VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        IdUsuario   INT NOT NULL CONSTRAINT FK_NotaMant_Usuario REFERENCES seg.Usuario(IdUsuario),
        Fecha       DATETIME2(0) NOT NULL CONSTRAINT DF_NotaMant_Fecha DEFAULT SYSDATETIME());
    CREATE INDEX IX_NotaMant_Solicitud ON hab.NotaMantenimiento(IdSolicitud, Fecha);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- La puede crear una camarista, recepción o mantenimiento. Asignar técnico al crearla exige MANTENIMIENTO:E
CREATE OR ALTER PROCEDURE hab.sp_ReportarMantenimiento
    @IdHabitacion INT = NULL, @Ubicacion VARCHAR(100) = NULL, @Descripcion VARCHAR(500), @Prioridad VARCHAR(8) = 'MEDIA',
    @FueraDeServicio BIT = 0, @IdTecnico INT = NULL, @IdSolicitudOrigen INT = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'C';
    IF @IdTecnico IS NOT NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    SET @Ubicacion = NULLIF(LTRIM(RTRIM(@Ubicacion)), '');
    IF @Descripcion IS NULL THROW 50231, N'Describa el problema.', 1;
    IF @IdSolicitudOrigen IS NOT NULL
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitudOrigen)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        -- Sin lugar indicado, el problema adicional es en el mismo lugar que la solicitud de origen
        IF @IdHabitacion IS NULL AND @Ubicacion IS NULL
            SELECT @IdHabitacion = IdHabitacion, @Ubicacion = Ubicacion
            FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitudOrigen;
    END
    IF @IdHabitacion IS NULL AND @Ubicacion IS NULL THROW 50233, N'Indique la habitación o la ubicación del problema.', 1;
    IF @FueraDeServicio = 1 AND @IdHabitacion IS NULL THROW 50239, N'Solo una habitación puede quedar fuera de servicio.', 1;
    IF @IdTecnico IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    BEGIN TRY
        BEGIN TRAN;
        IF @IdHabitacion IS NOT NULL
        BEGIN
            SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
            IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
            IF @FueraDeServicio = 1 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                                WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
                THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
            IF @FueraDeServicio = 1 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                                WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
                THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
        END
        INSERT hab.SolicitudMantenimiento(IdHabitacion, Ubicacion, Descripcion, Prioridad, FueraDeServicio, IdTecnico,
                                          IdSolicitudOrigen, ReportadoPor)
        VALUES (@IdHabitacion, @Ubicacion, @Descripcion, @Prioridad, @FueraDeServicio, @IdTecnico, @IdSolicitudOrigen, @IdUsuario);
        SET @IdSolicitud = SCOPE_IDENTITY();
        -- Habitación libre -> MANTENIMIENTO (no se entrega hoy). Ocupada o en limpieza conserva su estado
        IF @IdHabitacion IS NOT NULL
            UPDATE hab.Habitacion
            SET Estado = CASE WHEN @FueraDeServicio = 1 THEN 'FUERA_SERVICIO' WHEN Estado = 'DISPONIBLE' THEN 'MANTENIMIENTO' ELSE Estado END
            WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_AsignarTecnicoMantenimiento @IdSolicitud INT, @IdTecnico INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    UPDATE hab.SolicitudMantenimiento SET IdTecnico = @IdTecnico
    WHERE IdSolicitud = @IdSolicitud AND Estado IN ('PENDIENTE','EN_PROCESO');
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud ya está cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Si no tenía técnico, queda asignada a quien inicia la reparación
CREATE OR ALTER PROCEDURE hab.sp_IniciarReparacion @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    UPDATE s SET Estado = 'EN_PROCESO', FechaInicio = SYSDATETIME(),
                 IdTecnico = ISNULL(s.IdTecnico, (SELECT e.IdEmpleado FROM rh.Empleado e WHERE e.IdEmpleado = @IdUsuario AND e.Activo = 1))
    FROM hab.SolicitudMantenimiento s
    WHERE s.IdSolicitud = @IdSolicitud AND s.Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud no está pendiente: otro usuario ya la inició o fue cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_RegistrarNotaMantenimiento @IdSolicitud INT, @Texto VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    IF @Texto IS NULL THROW 50240, N'Escriba la observación.', 1;
    SELECT @Estado = Estado FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud;
    IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','EN_PROCESO') THROW 50236, N'La solicitud ya está cerrada.', 1;
    INSERT hab.NotaMantenimiento(IdSolicitud, Texto, IdUsuario) VALUES (@IdSolicitud, @Texto, @IdUsuario);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Al cerrar la última solicitud abierta, una habitación en MANTENIMIENTO vuelve a DISPONIBLE.
-- FUERA_SERVICIO se conserva hasta que alguien con MANTENIMIENTO:A autorice su disponibilidad
CREATE OR ALTER PROCEDURE hab.sp_FinalizarReparacion @IdSolicitud INT, @Resultado VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdHab INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Resultado = NULLIF(LTRIM(RTRIM(@Resultado)), '');
    IF @Resultado IS NULL THROW 50240, N'Describa el trabajo realizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdHab = IdHabitacion, @Estado = Estado FROM hab.SolicitudMantenimiento WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        IF @Estado <> 'EN_PROCESO' THROW 50236, N'La reparación no está en proceso: iníciela primero.', 1;
        UPDATE hab.SolicitudMantenimiento SET Estado = 'FINALIZADA', FechaFin = SYSDATETIME(), ResultadoFinal = @Resultado
        WHERE IdSolicitud = @IdSolicitud;
        IF @IdHab IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                                              WHERE IdHabitacion = @IdHab AND Estado IN ('PENDIENTE','EN_PROCESO'))
            UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHab AND Estado = 'MANTENIMIENTO';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Reportes duplicados o hechos por error (administración)
CREATE OR ALTER PROCEDURE hab.sp_CancelarSolicitudMantenimiento @IdSolicitud INT, @Motivo VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdHab INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'A';
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50240, N'Indique el motivo de la cancelación.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdHab = IdHabitacion, @Estado = Estado FROM hab.SolicitudMantenimiento WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        IF @Estado NOT IN ('PENDIENTE','EN_PROCESO') THROW 50236, N'La solicitud ya está cerrada.', 1;
        UPDATE hab.SolicitudMantenimiento SET Estado = 'CANCELADA', FechaInicio = ISNULL(FechaInicio, SYSDATETIME()), FechaFin = SYSDATETIME()
        WHERE IdSolicitud = @IdSolicitud;
        INSERT hab.NotaMantenimiento(IdSolicitud, Texto, IdUsuario) VALUES (@IdSolicitud, CONCAT('Cancelada: ', LEFT(@Motivo, 488)), @IdUsuario);
        IF @IdHab IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                                              WHERE IdHabitacion = @IdHab AND Estado IN ('PENDIENTE','EN_PROCESO'))
            UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHab AND Estado = 'MANTENIMIENTO';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Autorizar de nuevo la disponibilidad de una habitación fuera de servicio o en mantenimiento
CREATE OR ALTER PROCEDURE hab.sp_AutorizarDisponibilidad @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'A';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
        IF @Estado NOT IN ('FUERA_SERVICIO','MANTENIMIENTO')
            THROW 50241, N'La habitación no está fuera de servicio ni en mantenimiento.', 1;
        IF EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdHabitacion = @IdHabitacion AND Estado IN ('PENDIENTE','EN_PROCESO'))
            THROW 50238, N'Hay solicitudes de mantenimiento abiertas para esta habitación: finalícelas o cancélelas primero.', 1;
        UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelMantenimiento @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'PENDIENTE') AS Pendientes,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'EN_PROCESO') AS EnProceso,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'FINALIZADA'
                                                             AND FechaFin >= DATEADD(DAY, -30, CAST(SYSDATETIME() AS DATE))) AS Finalizadas30Dias,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado IN ('PENDIENTE','EN_PROCESO') AND Prioridad = 'URGENTE') AS Urgentes,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'FUERA_SERVICIO') AS HabitacionesFueraServicio,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'MANTENIMIENTO') AS HabitacionesEnMantenimiento;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- @Estado admite varios separados por coma: PENDIENTE,EN_PROCESO
CREATE OR ALTER PROCEDURE hab.sp_ListarSolicitudesMantenimiento
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Prioridad VARCHAR(8) = NULL, @IdHabitacion INT = NULL,
    @SoloAsignadasAMi BIT = 0, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, s.IdSolicitud, s.CodigoSolicitud, s.IdHabitacion, h.Codigo AS Habitacion,
           COALESCE(s.Ubicacion, CONCAT('Habitación ', h.Codigo)) AS Ubicacion, s.Descripcion, s.Prioridad, s.Estado,
           s.FueraDeServicio, h.Estado AS EstadoHabitacion, s.IdTecnico,
           IIF(t.IdPersona IS NULL, NULL, CONCAT(t.Nombre, ' ', t.Apellidos)) AS Tecnico,
           CONCAT(r.Nombre, ' ', r.Apellidos) AS ReportadoPor, s.FechaReporte, s.FechaInicio, s.FechaFin, s.IdSolicitudOrigen
    FROM hab.SolicitudMantenimiento s
    LEFT JOIN hab.Habitacion h ON h.IdHabitacion = s.IdHabitacion
    LEFT JOIN dbo.Persona t ON t.IdPersona = s.IdTecnico
    JOIN dbo.Persona r ON r.IdPersona = s.ReportadoPor
    WHERE (@Estado IS NULL OR s.Estado IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Prioridad IS NULL OR s.Prioridad = @Prioridad)
      AND (@IdHabitacion IS NULL OR s.IdHabitacion = @IdHabitacion)
      AND (@SoloAsignadasAMi = 0 OR s.IdTecnico = @IdUsuario)
    ORDER BY CASE s.Estado WHEN 'EN_PROCESO' THEN 0 WHEN 'PENDIENTE' THEN 1 ELSE 2 END,
             CASE s.Prioridad WHEN 'URGENTE' THEN 0 WHEN 'ALTA' THEN 1 WHEN 'MEDIA' THEN 2 ELSE 3 END,
             s.FechaReporte DESC, s.IdSolicitud DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle: la solicitud y sus observaciones (dos resultados)
CREATE OR ALTER PROCEDURE hab.sp_ObtenerSolicitudMantenimiento @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
        THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
    SELECT s.IdSolicitud, s.CodigoSolicitud, s.IdHabitacion, h.Codigo AS Habitacion,
           COALESCE(s.Ubicacion, CONCAT('Habitación ', h.Codigo)) AS Ubicacion, s.Descripcion, s.Prioridad, s.Estado,
           s.FueraDeServicio, h.Estado AS EstadoHabitacion, s.IdTecnico,
           IIF(t.IdPersona IS NULL, NULL, CONCAT(t.Nombre, ' ', t.Apellidos)) AS Tecnico,
           CONCAT(r.Nombre, ' ', r.Apellidos) AS ReportadoPor, s.FechaReporte, s.FechaInicio, s.FechaFin,
           s.ResultadoFinal, s.IdSolicitudOrigen, o.CodigoSolicitud AS CodigoSolicitudOrigen
    FROM hab.SolicitudMantenimiento s
    LEFT JOIN hab.Habitacion h ON h.IdHabitacion = s.IdHabitacion
    LEFT JOIN dbo.Persona t ON t.IdPersona = s.IdTecnico
    JOIN dbo.Persona r ON r.IdPersona = s.ReportadoPor
    LEFT JOIN hab.SolicitudMantenimiento o ON o.IdSolicitud = s.IdSolicitudOrigen
    WHERE s.IdSolicitud = @IdSolicitud;
    SELECT n.IdNota, n.Texto, n.Fecha, CONCAT(p.Nombre, ' ', p.Apellidos) AS Usuario
    FROM hab.NotaMantenimiento n JOIN dbo.Persona p ON p.IdPersona = n.IdUsuario
    WHERE n.IdSolicitud = @IdSolicitud
    ORDER BY n.Fecha, n.IdNota;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Empleados activos con el rol MANTENIMIENTO (para asignar técnico)
CREATE OR ALTER PROCEDURE hab.sp_ListarTecnicosMantenimiento @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT e.IdEmpleado, CONCAT(p.Nombre, ' ', p.Apellidos) AS Nombre,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento s WHERE s.IdTecnico = e.IdEmpleado AND s.Estado IN ('PENDIENTE','EN_PROCESO')) AS SolicitudesAbiertas
    FROM rh.Empleado e
    JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado
    WHERE e.Activo = 1
      AND EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                  WHERE ur.IdUsuario = e.IdEmpleado AND r.Codigo = 'MANTENIMIENTO' AND r.Activo = 1)
    ORDER BY p.Nombre, p.Apellidos;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO el bloque marcado 012.)
-- Salir de FUERA_SERVICIO es autorizar de nuevo la disponibilidad: exige HABITACIONES:A y que no queden
-- solicitudes de mantenimiento abiertas que la dejaron fuera de servicio
CREATE OR ALTER PROCEDURE hab.sp_CambiarEstadoHabitacion @IdHabitacion INT, @Estado VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF @Estado = 'OCUPADA' THROW 50047, N'El estado OCUPADA solo lo asigna el check-in.', 1;
    -- 012 (inicio)
    IF @Estado <> 'FUERA_SERVICIO' AND EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion AND Estado = 'FUERA_SERVICIO')
    BEGIN
        EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'A';
        IF EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                   WHERE IdHabitacion = @IdHabitacion AND FueraDeServicio = 1 AND Estado IN ('PENDIENTE','EN_PROCESO'))
            THROW 50238, N'Hay solicitudes de mantenimiento abiertas para esta habitación: finalícelas o cancélelas primero.', 1;
    END
    -- 012 (fin)
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
        THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
    IF @Estado = 'FUERA_SERVICIO' AND EXISTS (
               SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
    UPDATE hab.Habitacion SET Estado = @Estado WHERE IdHabitacion = @IdHabitacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   7. LIMPIEZA: quién limpia cada habitación y cuándo. "Pendiente" = Estado LIMPIEZA sin limpieza
   en curso (el check-out ya deja la habitación en LIMPIEZA). Una sola limpieza en curso por habitación
   ===================================================================================== */
IF OBJECT_ID('hab.Limpieza', 'U') IS NULL
BEGIN
    CREATE TABLE hab.Limpieza(
        IdLimpieza    INT IDENTITY(1,1) CONSTRAINT PK_Limpieza PRIMARY KEY,
        IdHabitacion  INT NOT NULL CONSTRAINT FK_Limpieza_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
        IdEmpleado    INT NOT NULL CONSTRAINT FK_Limpieza_Empleado REFERENCES rh.Empleado(IdEmpleado),
        Estado        VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Limpieza_Estado DEFAULT 'EN_PROCESO'
                      CONSTRAINT CK_Limpieza_Estado CHECK (Estado IN ('EN_PROCESO','FINALIZADA')),
        FechaInicio   DATETIME2(0) NOT NULL CONSTRAINT DF_Limpieza_Inicio DEFAULT SYSDATETIME(),
        FechaFin      DATETIME2(0) NULL,
        FinalizadaPor INT NULL CONSTRAINT FK_Limpieza_Finaliza REFERENCES seg.Usuario(IdUsuario),
        Observaciones VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        CONSTRAINT CK_Limpieza_Fechas CHECK ((Estado = 'EN_PROCESO' AND FechaFin IS NULL AND FinalizadaPor IS NULL)
                                          OR (Estado = 'FINALIZADA' AND FechaFin IS NOT NULL AND FechaFin >= FechaInicio AND FinalizadaPor IS NOT NULL)));
    CREATE UNIQUE INDEX UX_Limpieza_EnProceso ON hab.Limpieza(IdHabitacion) WHERE Estado = 'EN_PROCESO';
    CREATE INDEX IX_Limpieza_Fin ON hab.Limpieza(FechaFin) INCLUDE (IdHabitacion, IdEmpleado);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_IniciarLimpieza @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15), @Quien VARCHAR(170);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdUsuario AND Activo = 1)
        THROW 50222, N'Solo un empleado activo puede registrar limpiezas.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
        IF @Estado <> 'LIMPIEZA' THROW 50221, N'La habitación no está pendiente de limpieza.', 1;
        SELECT @Quien = CONCAT(p.Nombre, ' ', p.Apellidos)
        FROM hab.Limpieza l JOIN dbo.Persona p ON p.IdPersona = l.IdEmpleado
        WHERE l.IdHabitacion = @IdHabitacion AND l.Estado = 'EN_PROCESO';
        IF @Quien IS NOT NULL
        BEGIN
            DECLARE @msg NVARCHAR(250) = CONCAT(N'La habitación ya está en limpieza (', @Quien, N').');
            THROW 50223, @msg, 1;
        END
        INSERT hab.Limpieza(IdHabitacion, IdEmpleado) VALUES (@IdHabitacion, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Termina la limpieza. La habitación queda DISPONIBLE salvo que tenga solicitudes de mantenimiento abiertas
-- (entonces MANTENIMIENTO o FUERA_SERVICIO). Devuelve el estado final de la habitación
CREATE OR ALTER PROCEDURE hab.sp_FinalizarLimpieza @IdHabitacion INT, @Observaciones VARCHAR(300) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdLimpieza INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdLimpieza = l.IdLimpieza FROM hab.Limpieza l WITH (UPDLOCK, HOLDLOCK)
        WHERE l.IdHabitacion = @IdHabitacion AND l.Estado = 'EN_PROCESO';
        IF @IdLimpieza IS NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
                THROW 50220, N'La habitación no existe.', 1;
            THROW 50224, N'No hay una limpieza en curso en esa habitación: iníciela primero.', 1;
        END
        UPDATE hab.Limpieza SET Estado = 'FINALIZADA', FechaFin = SYSDATETIME(), FinalizadaPor = @IdUsuario,
                                Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), '')
        WHERE IdLimpieza = @IdLimpieza;
        UPDATE h SET Estado = CASE
                WHEN EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion
                             AND s.Estado IN ('PENDIENTE','EN_PROCESO') AND s.FueraDeServicio = 1) THEN 'FUERA_SERVICIO'
                WHEN EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion
                             AND s.Estado IN ('PENDIENTE','EN_PROCESO')) THEN 'MANTENIMIENTO'
                ELSE 'DISPONIBLE' END
        FROM hab.Habitacion h
        WHERE h.IdHabitacion = @IdHabitacion AND h.Estado = 'LIMPIEZA';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT h.IdHabitacion, h.Codigo, h.Estado FROM hab.Habitacion h WHERE h.IdHabitacion = @IdHabitacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estado de limpieza de cada habitación activa: PENDIENTE, EN_LIMPIEZA, LIMPIA (terminada hoy) o MANTENIMIENTO
CREATE OR ALTER FUNCTION hab.fn_EstadoLimpieza() RETURNS TABLE
AS RETURN
SELECT h.IdHabitacion, h.Codigo, h.Estado AS EstadoHabitacion, p.Numero AS Piso, p.IdEdificio, ed.Nombre AS Edificio,
       CASE WHEN a.IdLimpieza IS NOT NULL THEN 'EN_LIMPIEZA'
            WHEN h.Estado = 'LIMPIEZA' THEN 'PENDIENTE'
            WHEN h.Estado IN ('MANTENIMIENTO','FUERA_SERVICIO') THEN 'MANTENIMIENTO'
            WHEN u.IdLimpieza IS NOT NULL THEN 'LIMPIA' END AS EstadoLimpieza,
       COALESCE(a.IdLimpieza, u.IdLimpieza) AS IdLimpieza,
       COALESCE(a.IdEmpleado, u.IdEmpleado) AS IdEmpleado,
       COALESCE(a.FechaInicio, u.FechaInicio) AS FechaInicio, u.FechaFin,
       (SELECT COUNT(*) FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion AND s.Estado IN ('PENDIENTE','EN_PROCESO')) AS SolicitudesAbiertas
FROM hab.Habitacion h
JOIN hab.Piso p ON p.IdPiso = h.IdPiso
JOIN hab.Edificio ed ON ed.IdEdificio = p.IdEdificio
OUTER APPLY (SELECT TOP (1) l.IdLimpieza, l.IdEmpleado, l.FechaInicio FROM hab.Limpieza l
             WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'EN_PROCESO') a
OUTER APPLY (SELECT TOP (1) l.IdLimpieza, l.IdEmpleado, l.FechaInicio, l.FechaFin FROM hab.Limpieza l
             WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'FINALIZADA' AND l.FechaFin >= CAST(SYSDATETIME() AS DATE)
             ORDER BY l.FechaFin DESC) u
WHERE h.Activa = 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelLimpieza @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    SELECT ISNULL(SUM(IIF(EstadoLimpieza = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(EstadoLimpieza = 'EN_LIMPIEZA', 1, 0)), 0) AS EnLimpieza,
           ISNULL(SUM(IIF(EstadoLimpieza = 'LIMPIA', 1, 0)), 0) AS LimpiasHoy,
           ISNULL(SUM(IIF(EstadoLimpieza = 'MANTENIMIENTO', 1, 0)), 0) AS RequierenMantenimiento
    FROM hab.fn_EstadoLimpieza();
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla: Habitación | Piso | Estado de limpieza | Empleado
CREATE OR ALTER PROCEDURE hab.sp_ListarLimpieza
    @IdUsuario INT, @Estado VARCHAR(15) = NULL, @IdEdificio INT = NULL, @Pagina INT = 1, @Tamano INT = 100
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, e.IdHabitacion, e.Codigo AS Habitacion, e.Piso, e.IdEdificio, e.Edificio,
           e.EstadoHabitacion, e.EstadoLimpieza, e.IdLimpieza, e.IdEmpleado,
           IIF(p.IdPersona IS NULL, NULL, CONCAT(p.Nombre, ' ', p.Apellidos)) AS Empleado,
           e.FechaInicio, e.FechaFin, e.SolicitudesAbiertas
    FROM hab.fn_EstadoLimpieza() e
    LEFT JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado
    WHERE e.EstadoLimpieza IS NOT NULL
      AND (@Estado IS NULL OR e.EstadoLimpieza = @Estado)
      AND (@IdEdificio IS NULL OR e.IdEdificio = @IdEdificio)
    ORDER BY CASE e.EstadoLimpieza WHEN 'EN_LIMPIEZA' THEN 0 WHEN 'PENDIENTE' THEN 1 WHEN 'MANTENIMIENTO' THEN 2 ELSE 3 END, e.Codigo
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- "Ver detalles": últimas limpiezas de una habitación
CREATE OR ALTER PROCEDURE hab.sp_HistorialLimpieza @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50220, N'La habitación no existe.', 1;
    SELECT TOP (30) l.IdLimpieza, l.Estado, l.FechaInicio, l.FechaFin, l.Observaciones,
           CONCAT(p.Nombre, ' ', p.Apellidos) AS Empleado,
           IIF(f.IdPersona IS NULL, NULL, CONCAT(f.Nombre, ' ', f.Apellidos)) AS FinalizadaPor
    FROM hab.Limpieza l
    JOIN dbo.Persona p ON p.IdPersona = l.IdEmpleado
    LEFT JOIN dbo.Persona f ON f.IdPersona = l.FinalizadaPor
    WHERE l.IdHabitacion = @IdHabitacion
    ORDER BY l.FechaInicio DESC, l.IdLimpieza DESC;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   8. COCTELERÍA: las bebidas del bar se piden al restaurante, a la habitación o a la piscina
   (siempre a la cuenta de una estadía activa). El bartender trabaja por línea de pedido; un pedido
   solo de bar avanza solo. En pedidos mixtos la cocina sigue manejando el estado del pedido
   ===================================================================================== */
IF COL_LENGTH('coc.CategoriaMenu', 'Area') IS NULL
    ALTER TABLE coc.CategoriaMenu ADD Area VARCHAR(6) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_CategoriaMenu_Area DEFAULT 'COCINA'
        CONSTRAINT CK_CategoriaMenu_Area CHECK (Area IN ('COCINA','BAR'));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Clasificación inicial: la categoría de bebidas la prepara el bar (se puede cambiar con coc.sp_CambiarAreaCategoria)
UPDATE coc.CategoriaMenu SET Area = 'BAR' WHERE Nombre = N'Bebidas' AND Area = 'COCINA'
    AND NOT EXISTS (SELECT 1 FROM coc.CategoriaMenu WHERE Area = 'BAR');
IF COL_LENGTH('coc.Pedido', 'Destino') IS NULL
    ALTER TABLE coc.Pedido ADD
        Destino   VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Pedido_Destino DEFAULT 'HABITACION'
                  CONSTRAINT CK_Pedido_Destino CHECK (Destino IN ('HABITACION','RESTAURANTE','PISCINA')),
        Ubicacion VARCHAR(30) COLLATE Modern_Spanish_CI_AS NULL;     -- mesa del restaurante o lugar en la piscina
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('coc.CK_Pedido_Ubicacion', 'C') IS NULL
    ALTER TABLE coc.Pedido WITH CHECK ADD CONSTRAINT CK_Pedido_Ubicacion CHECK (Destino = 'HABITACION' OR Ubicacion IS NOT NULL);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Avance del bar por línea (sin fila = PENDIENTE). Va aparte porque el detalle de un pedido
-- confirmado no se puede modificar (coc.trg_PedidoDetalle_Validar)
IF OBJECT_ID('coc.PreparacionBar', 'U') IS NULL
    CREATE TABLE coc.PreparacionBar(
        IdPedidoDetalle INT NOT NULL CONSTRAINT PK_PreparacionBar PRIMARY KEY
                        CONSTRAINT FK_PreparacionBar_Detalle REFERENCES coc.PedidoDetalle(IdPedidoDetalle),
        Estado          VARCHAR(15) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_PreparacionBar_Estado CHECK (Estado IN ('EN_PREPARACION','LISTO')),
        IdBartender     INT NOT NULL CONSTRAINT FK_PreparacionBar_Usuario REFERENCES seg.Usuario(IdUsuario),
        FechaInicio     DATETIME2(0) NOT NULL CONSTRAINT DF_PreparacionBar_Inicio DEFAULT SYSDATETIME(),
        FechaListo      DATETIME2(0) NULL,
        CONSTRAINT CK_PreparacionBar_Fechas CHECK ((Estado = 'EN_PREPARACION' AND FechaListo IS NULL)
                                                OR (Estado = 'LISTO' AND FechaListo IS NOT NULL AND FechaListo >= FechaInicio)));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; los parámetros nuevos son opcionales y van al final.)
-- @Destino: HABITACION (por defecto, como antes), RESTAURANTE o PISCINA con @Ubicacion (mesa o lugar).
-- @SoloBar = 1: pedido de Coctelería, todos los productos deben ser del bar.
-- Si el servicio tiene horario configurado en adm.HorarioServicio, fuera de él no se reciben pedidos
-- @Items (JSON): [{"IdProducto":3,"Cantidad":2}, ...]
CREATE OR ALTER PROCEDURE coc.sp_CrearPedido @IdReservaHabitacion INT, @Items VARCHAR(MAX), @Notas VARCHAR(300) = NULL,
                                    @IdClienteSolicitante INT = NULL, @IdPedido INT OUTPUT,
                                    @Destino VARCHAR(12) = 'HABITACION', @Ubicacion VARCHAR(30) = NULL, @SoloBar BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Det TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL);
    DECLARE @IdHab INT, @IdCliente INT, @EstadoRes VARCHAR(12), @EstadoLin VARCHAR(10), @MinPrep INT, @Cola INT;
    -- 012 (inicio)
    DECLARE @Servicio VARCHAR(20), @MsgHorario NVARCHAR(200);
    SET @Destino = ISNULL(@Destino, 'HABITACION');
    SET @Ubicacion = NULLIF(LTRIM(RTRIM(@Ubicacion)), '');
    IF @Destino NOT IN ('HABITACION','RESTAURANTE','PISCINA') THROW 50255, N'Destino inválido: HABITACION, RESTAURANTE o PISCINA.', 1;
    IF @Destino <> 'HABITACION' AND @Ubicacion IS NULL THROW 50256, N'Indique la mesa o el lugar de entrega.', 1;
    IF @Destino = 'HABITACION' SET @Ubicacion = NULL;
    -- 012 (fin)
    IF ISNULL(ISJSON(@Items), 0) = 0 THROW 50070, N'Detalle del pedido inválido.', 1;
    INSERT @Det(IdProducto, Cantidad)
    SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Items) WITH (IdProducto INT, Cantidad INT)
    WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
    IF NOT EXISTS (SELECT 1 FROM @Det) OR EXISTS (SELECT 1 FROM @Det WHERE Cantidad NOT BETWEEN 1 AND 50)
        THROW 50071, N'Cantidades inválidas (1 a 50 por producto).', 1;
    -- 012 (inicio)
    IF @SoloBar = 1 AND EXISTS (SELECT 1 FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto
                                JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area <> 'BAR')
        THROW 50250, N'Coctelería solo registra productos del bar.', 1;
    SET @Servicio = CASE WHEN @SoloBar = 1 THEN 'COCTELERIA'
                         WHEN @Destino = 'HABITACION' THEN 'SERVICIO_HABITACION' ELSE @Destino END;
    IF adm.fn_ServicioAbierto(@Servicio) = 0
    BEGIN
        SET @MsgHorario = CONCAT(N'El servicio (', @Servicio, N') está fuera de su horario de atención.');
        THROW 50251, @MsgHorario, 1;
    END
    -- 012 (fin)
    SELECT @IdHab = lin.IdHabitacion, @IdCliente = r.IdCliente, @EstadoRes = r.Estado, @EstadoLin = lin.Estado
    FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
    IF @IdHab IS NULL OR @EstadoRes <> 'CHECKIN' OR @EstadoLin <> 'ACTIVA'
        THROW 50072, N'Solo se puede pedir servicio a la habitación durante una estadía activa.', 1;
    IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        -- Verificación en tiempo real: bloquea los productos para que dos pedidos no se lleven la última unidad
        IF EXISTS (SELECT 1 FROM @Det d LEFT JOIN coc.ProductoMenu p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = d.IdProducto
                   WHERE p.IdProducto IS NULL OR p.Disponible = 0 OR (p.Stock IS NOT NULL AND p.Stock < d.Cantidad))
            THROW 50073, N'Uno o más productos no están disponibles o no hay existencias suficientes.', 1;
        SELECT @MinPrep = MAX(p.MinutosPreparacion) FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        SELECT @Cola = COUNT(*) FROM coc.Pedido WHERE Estado IN ('CONFIRMADO','EN_PREPARACION');
        INSERT coc.Pedido(IdReservaHabitacion, IdHabitacion, Notas, MinPreparacionEst, MinEmpaqueEst, MinEntregaEst, Destino, Ubicacion)
        VALUES (@IdReservaHabitacion, @IdHab, @Notas,
                @MinPrep + @Cola * CAST(dbo.fn_Param('MIN_POR_PEDIDO_EN_COLA') AS INT),
                CAST(dbo.fn_Param('MIN_EMPAQUE') AS INT), CAST(dbo.fn_Param('MIN_ENTREGA') AS INT), @Destino, @Ubicacion);
        SET @IdPedido = SCOPE_IDENTITY();
        INSERT coc.PedidoDetalle(IdPedido, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdPedido, d.IdProducto, d.Cantidad, p.Precio FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido = @IdPedido;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estado de cada línea del bar: PENDIENTE, EN_PREPARACION, LISTO, ENTREGADO o CANCELADO
CREATE OR ALTER FUNCTION coc.fn_LineasBar() RETURNS TABLE
AS RETURN
SELECT d.IdPedidoDetalle, d.IdPedido, d.IdProducto, pm.Nombre AS Producto, d.Cantidad, d.Notas AS NotasLinea,
       p.Estado AS EstadoPedido, p.Destino, p.Ubicacion, p.Notas, p.FechaPedido, h.Codigo AS Habitacion,
       CASE WHEN p.Estado = 'CANCELADO' THEN 'CANCELADO'
            WHEN p.Estado IN ('EN_CAMINO','ENTREGADO') THEN 'ENTREGADO'
            WHEN b.Estado = 'LISTO' OR p.Estado = 'EMPAQUETADO' THEN 'LISTO'
            WHEN b.Estado = 'EN_PREPARACION' THEN 'EN_PREPARACION'
            ELSE 'PENDIENTE' END AS EstadoLinea,
       b.IdBartender, b.FechaInicio, b.FechaListo, p.FechaEntregado,
       CAST(CASE WHEN EXISTS (SELECT 1 FROM coc.PedidoDetalle d2 JOIN coc.ProductoMenu p2 ON p2.IdProducto = d2.IdProducto
                              JOIN coc.CategoriaMenu c2 ON c2.IdCategoria = p2.IdCategoria
                              WHERE d2.IdPedido = d.IdPedido AND c2.Area <> 'BAR') THEN 0 ELSE 1 END AS BIT) AS SoloBar
FROM coc.PedidoDetalle d
JOIN coc.Pedido p ON p.IdPedido = d.IdPedido
JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria AND c.Area = 'BAR'
JOIN hab.Habitacion h ON h.IdHabitacion = p.IdHabitacion
LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_PanelBar @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT ISNULL(SUM(IIF(EstadoLinea = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(EstadoLinea = 'EN_PREPARACION', 1, 0)), 0) AS EnPreparacion,
           ISNULL(SUM(IIF(EstadoLinea = 'LISTO', 1, 0)), 0) AS Listos,
           ISNULL(SUM(IIF(EstadoLinea = 'ENTREGADO' AND FechaEntregado >= CAST(SYSDATETIME() AS DATE), 1, 0)), 0) AS EntregadosHoy
    FROM coc.fn_LineasBar()
    WHERE EstadoLinea IN ('PENDIENTE','EN_PREPARACION','LISTO') OR FechaPedido >= DATEADD(DAY, -1, CAST(SYSDATETIME() AS DATE));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla: Pedido | Mesa/Habitación | Bebida | Cantidad | Estado. Sin @Estado: lo que está en curso
CREATE OR ALTER PROCEDURE coc.sp_ListarBar
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Fecha DATE = NULL, @Pagina INT = 1, @Tamano INT = 100
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, l.IdPedidoDetalle, l.IdPedido, l.Destino, l.Ubicacion, l.Habitacion,
           l.IdProducto, l.Producto, l.Cantidad, l.EstadoLinea, l.EstadoPedido, l.SoloBar, l.Notas, l.FechaPedido,
           l.FechaInicio, l.FechaListo, IIF(u.IdPersona IS NULL, NULL, CONCAT(u.Nombre, ' ', u.Apellidos)) AS Bartender
    FROM coc.fn_LineasBar() l
    LEFT JOIN dbo.Persona u ON u.IdPersona = l.IdBartender
    WHERE ((@Estado IS NULL AND l.EstadoLinea IN ('PENDIENTE','EN_PREPARACION','LISTO'))
           OR l.EstadoLinea IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Fecha IS NULL OR CAST(l.FechaPedido AS DATE) = @Fecha)
    ORDER BY CASE l.EstadoLinea WHEN 'PENDIENTE' THEN 0 WHEN 'EN_PREPARACION' THEN 1 WHEN 'LISTO' THEN 2 ELSE 3 END,
             l.FechaPedido, l.IdPedidoDetalle
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Avanza un pedido solo de bar por las etapas válidas hasta @Destino (respeta dbo.TransicionEstado)
CREATE OR ALTER PROCEDURE coc.sp_AvanzarPedidoBar @IdPedido INT, @Hasta VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Actual VARCHAR(15) = (SELECT Estado FROM coc.Pedido WHERE IdPedido = @IdPedido);
    IF @Actual = 'PENDIENTE'
    BEGIN
        UPDATE coc.Pedido SET Estado = 'CONFIRMADO', FechaConfirmado = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'PENDIENTE';
        SET @Actual = 'CONFIRMADO';
    END
    IF @Actual = 'CONFIRMADO'
    BEGIN
        UPDATE coc.Pedido SET Estado = 'EN_PREPARACION', FechaPreparacion = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'CONFIRMADO';
        SET @Actual = 'EN_PREPARACION';
    END
    IF @Hasta = 'EMPAQUETADO' AND @Actual = 'EN_PREPARACION'
        UPDATE coc.Pedido SET Estado = 'EMPAQUETADO', FechaEmpaquetado = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'EN_PREPARACION';
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_IniciarPreparacionBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        IF EXISTS (SELECT 1 FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle)
            THROW 50253, N'Esa bebida ya está en preparación o lista.', 1;
        INSERT coc.PreparacionBar(IdPedidoDetalle, Estado, IdBartender) VALUES (@IdPedidoDetalle, 'EN_PREPARACION', @IdUsuario);
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EN_PREPARACION', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Bebida lista. Si el pedido es solo de bar y ya no quedan bebidas por preparar, pasa a EMPAQUETADO
-- (listo para que el mesero lo lleve, igual que un pedido de cocina)
CREATE OR ALTER PROCEDURE coc.sp_MarcarListoBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT, @EstadoLinea VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        SELECT @EstadoLinea = Estado FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @EstadoLinea = 'LISTO' THROW 50253, N'Esa bebida ya está lista.', 1;
        IF @EstadoLinea IS NULL
            INSERT coc.PreparacionBar(IdPedidoDetalle, Estado, IdBartender, FechaListo)
            VALUES (@IdPedidoDetalle, 'LISTO', @IdUsuario, SYSDATETIME());
        ELSE
            UPDATE coc.PreparacionBar SET Estado = 'LISTO', FechaListo = SYSDATETIME() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 AND NOT EXISTS (SELECT 1 FROM coc.PedidoDetalle d
                                        LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle
                                        WHERE d.IdPedido = @IdPedido AND ISNULL(b.Estado, '') <> 'LISTO')
            EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EMPAQUETADO', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Productos del bar (formulario del mesero y "reportar agotado")
CREATE OR ALTER PROCEDURE coc.sp_ListarProductosBar @IdUsuario INT, @SoloDisponibles BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT p.IdProducto, p.Nombre, p.Descripcion, p.Precio, p.Stock, p.Disponible, c.Nombre AS Categoria
    FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria
    WHERE c.Area = 'BAR' AND c.Activa = 1
      AND (@SoloDisponibles = 0 OR (p.Disponible = 1 AND (p.Stock IS NULL OR p.Stock > 0)))
    ORDER BY c.Nombre, p.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- El bartender saca un producto del menú (no cambia precios ni existencias)
CREATE OR ALTER PROCEDURE coc.sp_ReportarAgotadoBar @IdProducto INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Area VARCHAR(6);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    SELECT @Area = c.Area FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE p.IdProducto = @IdProducto;
    IF @Area IS NULL THROW 50259, N'El producto no existe.', 1;
    IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
    UPDATE coc.ProductoMenu SET Disponible = 0 WHERE IdProducto = @IdProducto;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Categorías del menú con el área que las prepara (Restaurante)
CREATE OR ALTER PROCEDURE coc.sp_ListarCategoriasArea @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'V';
    SELECT c.IdCategoria, c.Nombre, c.Area, c.Activa, (SELECT COUNT(*) FROM coc.ProductoMenu p WHERE p.IdCategoria = c.IdCategoria) AS Productos
    FROM coc.CategoriaMenu c ORDER BY c.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estadías activas para que el mesero cargue el pedido a la habitación del huésped (por habitación, código o nombre)
CREATE OR ALTER PROCEDURE coc.sp_BuscarEstadiasActivas @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT TOP (30) l.IdReservaHabitacion, r.IdReserva, r.CodigoReserva, h.Codigo AS Habitacion,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, r.FechaSalida
    FROM res.ReservaHabitacion l
    JOIN res.Reserva r ON r.IdReserva = l.IdReserva AND r.Estado = 'CHECKIN'
    JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    WHERE l.Estado = 'ACTIVA'
      AND (@Texto IS NULL OR h.Codigo LIKE CONCAT('%', @Texto, '%') OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%'))
    ORDER BY h.Codigo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Qué categorías prepara el bar (Restaurante / COCINA:E)
CREATE OR ALTER PROCEDURE coc.sp_CambiarAreaCategoria @IdCategoria INT, @Area VARCHAR(6), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    IF @Area NOT IN ('COCINA','BAR') THROW 50254, N'Área inválida: COCINA o BAR.', 1;
    UPDATE coc.CategoriaMenu SET Area = @Area WHERE IdCategoria = @IdCategoria;
    IF @@ROWCOUNT = 0 THROW 50259, N'La categoría no existe.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   9. APROBACIONES DEL JEFE GENERAL
   - Una solicitud guarda la operación (Datos JSON), quién la pidió y por qué.
   - Solo el Jefe General la resuelve (APROBACIONES:E y NivelAutoridad >= 100), con fecha, hora y motivo.
   - Aprobar y ejecutar ocurren en la MISMA transacción; el UPDATE ... WHERE Estado = 'PENDIENTE' y el
     trigger de control garantizan que una solicitud no se resuelve ni se ejecuta dos veces.
   - Si quien registra la operación ya es el Jefe General, queda aprobada por él en el acto.
   ===================================================================================== */
IF OBJECT_ID('adm.SolicitudAprobacion', 'U') IS NULL
BEGIN
    CREATE TABLE adm.SolicitudAprobacion(
        IdSolicitud        INT IDENTITY(1,1) CONSTRAINT PK_SolicitudAprobacion PRIMARY KEY,
        CodigoSolicitud    AS ('APR-' + RIGHT('000000' + CAST(IdSolicitud AS VARCHAR(10)), 6)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        Tipo               VARCHAR(30) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Tipo CHECK (Tipo IN
                               ('DESCUENTO_EXTRAORDINARIO','CAMBIO_SALARIO','CAMBIO_TARIFA_HABITACION','CAMBIO_PRECIO_PRODUCTO',
                                'DEVOLUCION_EXCEPCIONAL','CANCELACION_EXCEPCIONAL','CAMBIO_PARAMETRO','OTRA')),
        Entidad            VARCHAR(20) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Entidad CHECK (Entidad IN
                               ('RESERVA','EMPLEADO','TIPO_HABITACION','PRODUCTO','PARAMETRO','GENERAL')),
        IdEntidad          INT NULL,
        Referencia         VARCHAR(50) COLLATE Modern_Spanish_CI_AS NULL,           -- clave legible (código de reserva, parámetro...)
        Resumen            VARCHAR(300) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Datos              VARCHAR(MAX) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Datos CHECK (ISJSON(Datos) = 1),
        Motivo             VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Estado             VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudAprob_Estado DEFAULT 'PENDIENTE'
                           CONSTRAINT CK_SolicitudAprob_Estado CHECK (Estado IN ('PENDIENTE','APROBADA','RECHAZADA','CANCELADA')),
        SolicitadoPor      INT NOT NULL CONSTRAINT FK_SolicitudAprob_Solicita REFERENCES seg.Usuario(IdUsuario),
        FechaSolicitud     DATETIME2(0) NOT NULL CONSTRAINT DF_SolicitudAprob_Fecha DEFAULT SYSDATETIME(),
        ResueltoPor        INT NULL CONSTRAINT FK_SolicitudAprob_Resuelve REFERENCES seg.Usuario(IdUsuario),
        FechaResolucion    DATETIME2(0) NULL,
        MotivoResolucion   VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        FechaEjecucion     DATETIME2(0) NULL,
        ResultadoEjecucion VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        RowVer             ROWVERSION,
        CONSTRAINT CK_SolicitudAprob_Resolucion CHECK (
               (Estado = 'PENDIENTE' AND ResueltoPor IS NULL AND FechaResolucion IS NULL AND MotivoResolucion IS NULL)
            OR (Estado IN ('APROBADA','RECHAZADA','CANCELADA') AND ResueltoPor IS NOT NULL AND FechaResolucion IS NOT NULL
                AND MotivoResolucion IS NOT NULL)),
        CONSTRAINT CK_SolicitudAprob_Ejecucion CHECK (FechaEjecucion IS NULL OR Estado = 'APROBADA'));
    -- No puede haber dos solicitudes pendientes de la misma operación sobre el mismo registro
    CREATE UNIQUE INDEX UX_SolicitudAprob_PendienteEntidad ON adm.SolicitudAprobacion(Tipo, Entidad, IdEntidad)
        WHERE Estado = 'PENDIENTE' AND IdEntidad IS NOT NULL;
    CREATE UNIQUE INDEX UX_SolicitudAprob_PendienteReferencia ON adm.SolicitudAprobacion(Tipo, Referencia)
        WHERE Estado = 'PENDIENTE' AND IdEntidad IS NULL AND Referencia IS NOT NULL;
    CREATE INDEX IX_SolicitudAprob_Estado ON adm.SolicitudAprobacion(Estado, FechaSolicitud);
    CREATE INDEX IX_SolicitudAprob_Solicitante ON adm.SolicitudAprobacion(SolicitadoPor, FechaSolicitud);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Historial inmutable: lo pedido no cambia, una resolución no se cambia y la ejecución se registra una vez
CREATE OR ALTER TRIGGER adm.trg_SolicitudAprobacion_Control ON adm.SolicitudAprobacion AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 50279, N'Las solicitudes de aprobación no se eliminan.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdSolicitud = i.IdSolicitud
               WHERE i.Tipo <> d.Tipo OR i.Entidad <> d.Entidad OR ISNULL(i.IdEntidad, -1) <> ISNULL(d.IdEntidad, -1)
                  OR i.Datos <> d.Datos OR i.Motivo <> d.Motivo OR i.SolicitadoPor <> d.SolicitadoPor
                  OR i.FechaSolicitud <> d.FechaSolicitud
                  OR (d.Estado <> 'PENDIENTE' AND (i.Estado <> d.Estado OR ISNULL(i.ResueltoPor, -1) <> ISNULL(d.ResueltoPor, -1)
                                                   OR ISNULL(i.MotivoResolucion, '') <> ISNULL(d.MotivoResolucion, '')))
                  OR (d.FechaEjecucion IS NOT NULL AND (i.FechaEjecucion <> d.FechaEjecucion
                                                       OR ISNULL(i.ResultadoEjecucion, '') <> ISNULL(d.ResultadoEjecucion, ''))))
        THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Ejecuta la operación de una solicitud APROBADA y todavía sin ejecutar (interno: no lo llama la API)
CREATE OR ALTER PROCEDURE adm.sp_EjecutarSolicitud @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Tipo VARCHAR(30), @Datos VARCHAR(MAX), @IdEntidad INT, @Referencia VARCHAR(50), @Codigo VARCHAR(10),
            @Motivo VARCHAR(500), @Resultado VARCHAR(300), @Filas INT, @IdDescuento INT, @MotivoCancel VARCHAR(300);
    SELECT @Tipo = Tipo, @Datos = Datos, @IdEntidad = IdEntidad, @Referencia = Referencia, @Codigo = CodigoSolicitud, @Motivo = Motivo
    FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK)
    WHERE IdSolicitud = @IdSolicitud AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
    IF @Tipo IS NULL THROW 50261, N'La solicitud no está aprobada o ya fue ejecutada.', 1;

    -- Los triggers de tarifas y salarios reconocen esta marca como una operación autorizada
    EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = @IdSolicitud;
    BEGIN TRY
        IF @Tipo = 'DESCUENTO_EXTRAORDINARIO'
        BEGIN
            -- Cortesía de un solo uso creada para esta reservación y aplicada por el Jefe General
            INSERT res.Descuento(Codigo, Nombre, Clase, Tipo, Valor, AplicaA, UsosMaximos)
            VALUES (NULL, LEFT(CONCAT('Descuento extraordinario ', @Codigo), 80), 'CORTESIA',
                    JSON_VALUE(@Datos, '$.Tipo'), CAST(JSON_VALUE(@Datos, '$.Valor') AS DECIMAL(12,2)),
                    JSON_VALUE(@Datos, '$.AplicaA'), 1);
            SET @IdDescuento = SCOPE_IDENTITY();
            EXEC res.sp_AplicarDescuento @IdReserva = @IdEntidad, @IdDescuento = @IdDescuento, @IdUsuario = @IdUsuario;
            SET @Resultado = 'Descuento aplicado a la reservación.';
        END
        ELSE IF @Tipo = 'CAMBIO_SALARIO'
        BEGIN
            UPDATE rh.Empleado
            SET TipoSalario = JSON_VALUE(@Datos, '$.TipoSalario'), MontoSalario = CAST(JSON_VALUE(@Datos, '$.MontoSalario') AS DECIMAL(12,2))
            WHERE IdEmpleado = @IdEntidad
              AND TipoSalario = JSON_VALUE(@Datos, '$.TipoSalarioAnterior')
              AND MontoSalario = CAST(JSON_VALUE(@Datos, '$.MontoSalarioAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Salario actualizado.';
        END
        ELSE IF @Tipo = 'CAMBIO_TARIFA_HABITACION'
        BEGIN
            UPDATE hab.TipoHabitacion
            SET PrecioNoche = CAST(JSON_VALUE(@Datos, '$.PrecioNoche') AS DECIMAL(12,2)),
                PrecioPersonaExtra = CAST(JSON_VALUE(@Datos, '$.PrecioPersonaExtra') AS DECIMAL(12,2))
            WHERE IdTipoHabitacion = @IdEntidad
              AND PrecioNoche = CAST(JSON_VALUE(@Datos, '$.PrecioNocheAnterior') AS DECIMAL(12,2))
              AND PrecioPersonaExtra = CAST(JSON_VALUE(@Datos, '$.PrecioPersonaExtraAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Tarifa del tipo de habitación actualizada.';
        END
        ELSE IF @Tipo = 'CAMBIO_PRECIO_PRODUCTO'
        BEGIN
            UPDATE coc.ProductoMenu SET Precio = CAST(JSON_VALUE(@Datos, '$.Precio') AS DECIMAL(12,2))
            WHERE IdProducto = @IdEntidad AND Precio = CAST(JSON_VALUE(@Datos, '$.PrecioAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Precio del producto actualizado.';
        END
        ELSE IF @Tipo = 'CANCELACION_EXCEPCIONAL'
        BEGIN
            SET @MotivoCancel = LEFT(CONCAT('Cancelación excepcional ', @Codigo, ': ', @Motivo), 300);
            EXEC res.sp_CancelarReserva @IdReserva = @IdEntidad, @Motivo = @MotivoCancel, @IdUsuario = @IdUsuario,
                                        @MetodoReembolso = N'TRANSFERENCIA', @IdSolicitudAprobacion = @IdSolicitud;
            SET @Resultado = 'Reservación cancelada con la penalización autorizada.';
        END
        ELSE IF @Tipo = 'DEVOLUCION_EXCEPCIONAL'
        BEGIN
            INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
            VALUES (@IdEntidad, 'REEMBOLSO', JSON_VALUE(@Datos, '$.Metodo'), CAST(JSON_VALUE(@Datos, '$.Monto') AS DECIMAL(12,2)),
                    @Codigo, @IdUsuario);
            SET @Resultado = 'Devolución registrada como reembolso.';
        END
        ELSE IF @Tipo = 'CAMBIO_PARAMETRO'
        BEGIN
            UPDATE dbo.Parametro SET Valor = CAST(JSON_VALUE(@Datos, '$.Valor') AS DECIMAL(18,4))
            WHERE Clave = @Referencia AND Valor = CAST(JSON_VALUE(@Datos, '$.ValorAnterior') AS DECIMAL(18,4));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Parámetro actualizado.';
        END
        ELSE
            SET @Resultado = 'Excepción autorizada: no requiere una operación automática.';

        IF @Filas = 0
            THROW 50267, N'El dato cambió desde que se creó la solicitud: recházela y registre una nueva.', 1;
        EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = NULL;
    END TRY
    BEGIN CATCH
        EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = NULL;
        THROW;
    END CATCH
    UPDATE adm.SolicitudAprobacion SET FechaEjecucion = SYSDATETIME(), ResultadoEjecucion = @Resultado
    WHERE IdSolicitud = @IdSolicitud AND FechaEjecucion IS NULL;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Registra una solicitud (interno: lo llaman los procedimientos de cada módulo dentro de su transacción)
CREATE OR ALTER PROCEDURE adm.sp_CrearSolicitud
    @Tipo VARCHAR(30), @Entidad VARCHAR(20), @IdEntidad INT = NULL, @Referencia VARCHAR(50) = NULL,
    @Resumen VARCHAR(300), @Datos VARCHAR(MAX), @Motivo VARCHAR(500), @IdUsuario INT, @AutoAprobar BIT = 0,
    @IdSolicitud INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Existente VARCHAR(10), @msg NVARCHAR(300);
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50262, N'Indique el motivo de la solicitud.', 1;
    SELECT @Existente = CodigoSolicitud FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK)
    WHERE Estado = 'PENDIENTE' AND Tipo = @Tipo AND Entidad = @Entidad
      AND ((@IdEntidad IS NOT NULL AND IdEntidad = @IdEntidad) OR (@IdEntidad IS NULL AND Referencia = @Referencia));
    IF @Existente IS NOT NULL
    BEGIN
        SET @msg = CONCAT(N'Ya existe una solicitud pendiente para esta operación (', @Existente,
                          N'): espere la decisión del Jefe General o cancélela.');
        THROW 50266, @msg, 1;
    END
    INSERT adm.SolicitudAprobacion(Tipo, Entidad, IdEntidad, Referencia, Resumen, Datos, Motivo, SolicitadoPor)
    VALUES (@Tipo, @Entidad, @IdEntidad, @Referencia, @Resumen, @Datos, @Motivo, @IdUsuario);
    SET @IdSolicitud = SCOPE_IDENTITY();
    IF @AutoAprobar = 1
    BEGIN
        UPDATE adm.SolicitudAprobacion
        SET Estado = 'APROBADA', ResueltoPor = @IdUsuario, FechaResolucion = SYSDATETIME(),
            MotivoResolucion = 'Registrada y aprobada directamente por el Jefe General.'
        WHERE IdSolicitud = @IdSolicitud;
        EXEC adm.sp_EjecutarSolicitud @IdSolicitud, @IdUsuario;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Aprobar o rechazar (solo el Jefe General). Al aprobar, la operación se ejecuta en la misma transacción
CREATE OR ALTER PROCEDURE adm.sp_ResolverSolicitud @IdSolicitud INT, @Aprobar BIT, @Motivo VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Solicitante INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'E';
    IF adm.fn_EsJefe(@IdUsuario) = 0 THROW 50263, N'Solo el Jefe General puede aprobar o rechazar solicitudes.', 1;
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50262, N'Indique el motivo de la decisión.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Solicitante = SolicitadoPor, @Estado = Estado
        FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50260, N'La solicitud de aprobación no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
        IF @Solicitante = @IdUsuario THROW 50264, N'No puede resolver una solicitud propia.', 1;
        UPDATE adm.SolicitudAprobacion
        SET Estado = IIF(@Aprobar = 1, 'APROBADA', 'RECHAZADA'), ResueltoPor = @IdUsuario,
            FechaResolucion = SYSDATETIME(), MotivoResolucion = @Motivo
        WHERE IdSolicitud = @IdSolicitud AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
        IF @Aprobar = 1 EXEC adm.sp_EjecutarSolicitud @IdSolicitud, @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Quien la pidió puede retirarla mientras siga pendiente
CREATE OR ALTER PROCEDURE adm.sp_CancelarSolicitud @IdSolicitud INT, @Motivo VARCHAR(500) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Solicitante INT, @Estado VARCHAR(10);
    SELECT @Solicitante = SolicitadoPor, @Estado = Estado FROM adm.SolicitudAprobacion WHERE IdSolicitud = @IdSolicitud;
    IF @Estado IS NULL OR @Solicitante <> @IdUsuario THROW 50260, N'La solicitud de aprobación no existe.', 1;
    IF @Estado <> 'PENDIENTE' THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
    UPDATE adm.SolicitudAprobacion
    SET Estado = 'CANCELADA', ResueltoPor = @IdUsuario, FechaResolucion = SYSDATETIME(),
        MotivoResolucion = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Retirada por quien la solicitó.')
    WHERE IdSolicitud = @IdSolicitud AND Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0 THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Otras excepciones administrativas: se registra la decisión del Jefe; no ejecutan nada automáticamente
CREATE OR ALTER PROCEDURE adm.sp_SolicitarExcepcion @Resumen VARCHAR(300), @Motivo VARCHAR(500), @IdUsuario INT,
                                                    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'C';
    SET @Resumen = NULLIF(LTRIM(RTRIM(@Resumen)), '');
    IF @Resumen IS NULL THROW 50262, N'Describa la excepción que se solicita.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'OTRA', 'GENERAL', NULL, NULL, @Resumen, '{}', @Motivo, @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Descuento a la medida (fuera del catálogo): siempre pasa por el Jefe General
CREATE OR ALTER PROCEDURE res.sp_SolicitarDescuentoExtraordinario
    @IdReserva INT, @Tipo VARCHAR(10), @Valor DECIMAL(12,2), @AplicaA VARCHAR(19) = 'HOSPEDAJE', @Motivo VARCHAR(500),
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @Sub DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300),
            @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'E';
    IF @Tipo NOT IN ('PORCENTAJE','MONTO') OR @AplicaA NOT IN ('HOSPEDAJE','TODO','SERVICIO_HABITACION')
        THROW 50270, N'Tipo de descuento inválido (PORCENTAJE o MONTO; aplica a HOSPEDAJE, TODO o SERVICIO_HABITACION).', 1;
    IF @Valor IS NULL OR @Valor <= 0 OR (@Tipo = 'PORCENTAJE' AND @Valor > 100)
        THROW 50271, N'El valor del descuento no es válido.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado, @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
    IF @Tipo = 'MONTO' AND @AplicaA = 'HOSPEDAJE' AND @Valor > @Sub THROW 50271, N'El descuento no puede superar el monto del hospedaje.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Tipo AS Tipo, @Valor AS Valor, @AplicaA AS AplicaA FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Descuento extraordinario de ', IIF(@Tipo = 'PORCENTAJE', CONCAT(FORMAT(@Valor, '0.##'), ' %'),
                          CONCAT('CRC ', FORMAT(@Valor, 'N2'))), ' en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DESCUENTO_EXTRAORDINARIO', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Cancelación con una penalización MENOR a la que fija la política de cancelación
CREATE OR ALTER PROCEDURE res.sp_SolicitarCancelacionExcepcional
    @IdReserva INT, @PorcentajePenalizacion DECIMAL(5,2), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @PctPolitica DECIMAL(5,2), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @PorcentajePenalizacion IS NULL OR @PorcentajePenalizacion < 0 OR @PorcentajePenalizacion > 100
        THROW 50273, N'El porcentaje de penalización debe estar entre 0 y 100.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;
    SELECT @PctPolitica = PorcentajeAplicado, @Pagado = MontoPagado FROM res.fn_CalculoCancelacion(@IdReserva, SYSDATETIME());
    IF @PorcentajePenalizacion >= @PctPolitica
    BEGIN
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' % de penalización: la excepción debe ser menor. ',
                          N'Para cancelar según la política use la cancelación normal.');
        THROW 50275, @msg, 1;
    END
    SET @Datos = (SELECT @IdReserva AS IdReserva, @PorcentajePenalizacion AS PorcentajePenalizacion,
                         @PctPolitica AS PorcentajePolitica, @Pagado AS MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Cancelar ', @Codigo, ' con ', FORMAT(@PorcentajePenalizacion, '0.##'), ' % de penalización (la política aplica ',
                          FORMAT(@PctPolitica, '0.##'), ' %)');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CANCELACION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Devolución mayor a lo que corresponde por política (ver res.sp_RegistrarPago)
CREATE OR ALTER PROCEDURE res.sp_SolicitarDevolucionExcepcional
    @IdReserva INT, @Monto DECIMAL(12,2), @Metodo VARCHAR(15), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @Metodo NOT IN ('SINPE','TRANSFERENCIA','TARJETA','EFECTIVO') THROW 50274, N'Método de devolución inválido.', 1;
    IF @Monto IS NULL OR @Monto <= 0 THROW 50276, N'El monto de la devolución debe ser mayor a cero.', 1;
    SELECT @Codigo = CodigoReserva, @Pagado = MontoPagado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Codigo IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Monto > @Pagado THROW 50276, N'El monto de la devolución supera lo pagado por el cliente.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Monto AS Monto, @Metodo AS Metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Salario: si cambia y quien lo pide no es el Jefe General, crea la solicitud; si no, devuelve NULL
-- (el backend guarda entonces el cambio normalmente)
CREATE OR ALTER PROCEDURE rh.sp_SolicitarCambioSalario
    @IdEmpleado INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoAnt VARCHAR(10), @MontoAnt DECIMAL(12,2), @Nombre VARCHAR(170), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'E';
    SELECT @TipoAnt = e.TipoSalario, @MontoAnt = e.MontoSalario, @Nombre = CONCAT(p.Nombre, ' ', p.Apellidos)
    FROM rh.Empleado e JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado WHERE e.IdEmpleado = @IdEmpleado;
    IF @TipoAnt IS NULL THROW 50272, N'El empleado no existe.', 1;
    IF @TipoSalario NOT IN ('MENSUAL','POR_HORA') OR @MontoSalario IS NULL OR @MontoSalario <= 0
        THROW 50271, N'El salario indicado no es válido.', 1;
    IF (@TipoSalario = @TipoAnt AND @MontoSalario = @MontoAnt) OR adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    SET @Datos = (SELECT @IdEmpleado AS IdEmpleado, @TipoSalario AS TipoSalario, @MontoSalario AS MontoSalario,
                         @TipoAnt AS TipoSalarioAnterior, @MontoAnt AS MontoSalarioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Salario de ', @Nombre, ': ', @TipoAnt, ' CRC ', FORMAT(@MontoAnt, 'N2'), ' -> ', @TipoSalario, ' CRC ',
                               FORMAT(@MontoSalario, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Modificación de salario registrada en Empleados.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado, NULL, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tarifa del tipo de habitación: más de PCT_CAMBIO_TARIFA_APROBACION (15 %) en el precio por noche o por persona extra
-- requiere aprobación, salvo que lo haga el Jefe General. Devuelve NULL cuando el cambio se puede guardar directamente
CREATE OR ALTER PROCEDURE hab.sp_SolicitarCambioTarifa
    @IdTipoHabitacion INT, @PrecioNoche DECIMAL(12,2), @PrecioPersonaExtra DECIMAL(12,2), @Motivo VARCHAR(500) = NULL,
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @NocheAnt DECIMAL(12,2), @ExtraAnt DECIMAL(12,2), @Nombre NVARCHAR(60), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    SELECT @NocheAnt = PrecioNoche, @ExtraAnt = PrecioPersonaExtra, @Nombre = Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion;
    IF @NocheAnt IS NULL THROW 50280, N'El tipo de habitación no existe.', 1;
    IF adm.fn_EsJefe(@IdUsuario) = 1
       OR (adm.fn_RequiereAprobacionPrecio(@NocheAnt, @PrecioNoche) = 0 AND adm.fn_RequiereAprobacionPrecio(@ExtraAnt, @PrecioPersonaExtra) = 0)
        RETURN;
    SET @Datos = (SELECT @IdTipoHabitacion AS IdTipoHabitacion, @PrecioNoche AS PrecioNoche, @PrecioPersonaExtra AS PrecioPersonaExtra,
                         @NocheAnt AS PrecioNocheAnterior, @ExtraAnt AS PrecioPersonaExtraAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Tarifa de ', @Nombre, ': noche CRC ', FORMAT(@NocheAnt, 'N2'), ' -> ', FORMAT(@PrecioNoche, 'N2'),
                               '; persona extra CRC ', FORMAT(@ExtraAnt, 'N2'), ' -> ', FORMAT(@PrecioPersonaExtra, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de tarifa registrado en Habitaciones.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Precio de un producto del menú (servicios adicionales, cargos a la habitación, bebidas): misma regla del 15 %
CREATE OR ALTER PROCEDURE coc.sp_SolicitarCambioPrecio
    @IdProducto INT, @Precio DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Anterior DECIMAL(12,2), @Nombre NVARCHAR(80), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    SELECT @Anterior = Precio, @Nombre = Nombre FROM coc.ProductoMenu WHERE IdProducto = @IdProducto;
    IF @Anterior IS NULL THROW 50259, N'El producto no existe.', 1;
    IF adm.fn_EsJefe(@IdUsuario) = 1 OR adm.fn_RequiereAprobacionPrecio(@Anterior, @Precio) = 0 RETURN;
    SET @Datos = (SELECT @IdProducto AS IdProducto, @Precio AS Precio, @Anterior AS PrecioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Precio de ', @Nombre, ': CRC ', FORMAT(@Anterior, 'N2'), ' -> ', FORMAT(@Precio, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de precio registrado en Restaurante.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Red de seguridad en la BD para salarios: aunque alguien saltara el backend, un cambio de salario solo pasa si
-- lo hace el Jefe General o si viene de una solicitud aprobada. Sin usuario de sesión (instalación o mantenimiento
-- administrativo) no se bloquea. rh.Empleado ya tenía triggers (EF la tiene declarada con HasTrigger).
-- Las tarifas (hab.TipoHabitacion) y los precios (coc.ProductoMenu) NO llevan trigger: el backend actual los guarda
-- con SaveChanges (OUTPUT), que SQL Server rechaza en tablas con triggers; esa regla la aplican el backend y
-- hab.sp_SolicitarCambioTarifa / coc.sp_SolicitarCambioPrecio
CREATE OR ALTER TRIGGER rh.trg_Empleado_Salario ON rh.Empleado AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @IdUsuario INT = TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT);
    IF @IdUsuario IS NULL OR SESSION_CONTEXT(N'IdSolicitudAprobacion') IS NOT NULL OR adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
               WHERE i.MontoSalario <> d.MontoSalario OR i.TipoSalario <> d.TipoSalario)
        THROW 50268, N'Las modificaciones de salario requieren aprobación del Jefe General.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO el bloque marcado 012.)
-- Una devolución mayor al saldo a favor del cliente, o en una reservación cancelada o no presentada, es
-- excepcional: la registra el Jefe General o se pide con res.sp_SolicitarDevolucionExcepcional
CREATE OR ALTER PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    -- 012 (inicio)
    IF @TipoMovimiento = 'REEMBOLSO' AND adm.fn_EsJefe(@IdUsuario) = 0 AND EXISTS (
           SELECT 1 FROM res.Reserva r
           WHERE r.IdReserva = @IdReserva AND r.Estado <> 'EXPIRADA'
             AND (r.Estado IN ('CANCELADA','NO_SHOW') OR @Monto > IIF(r.MontoPagado > r.Total, r.MontoPagado - r.Total, 0)))
        THROW 50277, N'Esta devolución supera el saldo a favor del cliente: solicítela como devolución excepcional para que la apruebe el Jefe General.', 1;
    -- 012 (fin)
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO @IdSolicitudAprobacion y el bloque marcado 012.)
-- Con una cancelación excepcional APROBADA se aplica la penalización autorizada (nunca mayor a la de la política)
CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA', @IdSolicitudAprobacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200), @PctExc DECIMAL(5,2);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica VARCHAR(80) COLLATE Modern_Spanish_CI_AS, PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @IdSolicitudAprobacion IS NOT NULL AND @IdClienteSolicitante IS NOT NULL THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        -- 012 (inicio)
        IF @IdSolicitudAprobacion IS NOT NULL
        BEGIN
            SELECT @PctExc = CAST(JSON_VALUE(Datos, '$.PorcentajePenalizacion') AS DECIMAL(5,2))
            FROM adm.SolicitudAprobacion
            WHERE IdSolicitud = @IdSolicitudAprobacion AND Tipo = 'CANCELACION_EXCEPCIONAL' AND IdEntidad = @IdReserva
              AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
            IF @PctExc IS NULL THROW 50278, N'La aprobación indicada no corresponde a esta cancelación o ya se usó.', 1;
            UPDATE @Calc SET PorcentajeAplicado = @PctExc,
                             MontoRetenido = ROUND(MontoPagado * @PctExc / 100, 2),
                             MontoReembolso = MontoPagado - ROUND(MontoPagado * @PctExc / 100, 2)
            WHERE @PctExc < PorcentajeAplicado;
        END
        -- 012 (fin)

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
        SELECT @IdReserva, 'REEMBOLSO', @MetodoReembolso, MontoReembolso, 'CANCELACION', @IdUsuario
        FROM @Calc WHERE MontoReembolso > 0;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', FORMAT(k.MontoPagado, 'N2'), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      FORMAT(k.MontoRetenido, 'N2'), N'). Reembolso: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1, N' Se aplicó el beneficio de cliente frecuente.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM @Calc;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Paneles y consultas de Aprobaciones
CREATE OR ALTER PROCEDURE adm.sp_PanelAprobaciones @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'V';
    SELECT ISNULL(SUM(IIF(Estado = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(Estado = 'APROBADA', 1, 0)), 0) AS Aprobadas,
           ISNULL(SUM(IIF(Estado = 'RECHAZADA', 1, 0)), 0) AS Rechazadas,
           ISNULL(SUM(IIF(Estado = 'CANCELADA', 1, 0)), 0) AS Canceladas,
           ISNULL(SUM(IIF(Estado <> 'PENDIENTE' AND FechaResolucion >= CAST(SYSDATETIME() AS DATE), 1, 0)), 0) AS ResueltasHoy
    FROM adm.SolicitudAprobacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- @SoloPropias = 1 o sin APROBACIONES:V: solo las solicitudes del usuario
CREATE OR ALTER PROCEDURE adm.sp_ListarSolicitudes
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Tipo VARCHAR(30) = NULL, @Desde DATE = NULL, @Hasta DATE = NULL,
    @SoloPropias BIT = 0, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    IF seg.fn_TienePermiso(@IdUsuario, 'APROBACIONES', 'V') = 0 SET @SoloPropias = 1;
    SELECT COUNT(*) OVER () AS TotalFilas, s.IdSolicitud, s.CodigoSolicitud, s.Tipo, s.Entidad, s.IdEntidad, s.Referencia,
           s.Resumen, s.Motivo, s.Estado, s.SolicitadoPor, CONCAT(ps.Nombre, ' ', ps.Apellidos) AS Solicitante, s.FechaSolicitud,
           s.ResueltoPor, IIF(pr.IdPersona IS NULL, NULL, CONCAT(pr.Nombre, ' ', pr.Apellidos)) AS Resolutor,
           s.FechaResolucion, s.MotivoResolucion, s.FechaEjecucion, s.ResultadoEjecucion
    FROM adm.SolicitudAprobacion s
    JOIN dbo.Persona ps ON ps.IdPersona = s.SolicitadoPor
    LEFT JOIN dbo.Persona pr ON pr.IdPersona = s.ResueltoPor
    WHERE (@SoloPropias = 0 OR s.SolicitadoPor = @IdUsuario)
      AND (@Estado IS NULL OR s.Estado IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Tipo IS NULL OR s.Tipo = @Tipo)
      AND (@Desde IS NULL OR s.FechaSolicitud >= @Desde)
      AND (@Hasta IS NULL OR s.FechaSolicitud < DATEADD(DAY, 1, @Hasta))
    ORDER BY IIF(s.Estado = 'PENDIENTE', 0, 1), s.FechaSolicitud DESC, s.IdSolicitud DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle con los datos de la operación (JSON). Lo ve APROBACIONES:V o quien la pidió
CREATE OR ALTER PROCEDURE adm.sp_ObtenerSolicitud @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM adm.SolicitudAprobacion WHERE IdSolicitud = @IdSolicitud
                   AND (SolicitadoPor = @IdUsuario OR seg.fn_TienePermiso(@IdUsuario, 'APROBACIONES', 'V') = 1))
        THROW 50260, N'La solicitud de aprobación no existe.', 1;
    SELECT s.IdSolicitud, s.CodigoSolicitud, s.Tipo, s.Entidad, s.IdEntidad, s.Referencia, s.Resumen, s.Datos, s.Motivo, s.Estado,
           s.SolicitadoPor, CONCAT(ps.Nombre, ' ', ps.Apellidos) AS Solicitante, s.FechaSolicitud,
           s.ResueltoPor, IIF(pr.IdPersona IS NULL, NULL, CONCAT(pr.Nombre, ' ', pr.Apellidos)) AS Resolutor,
           s.FechaResolucion, s.MotivoResolucion, s.FechaEjecucion, s.ResultadoEjecucion
    FROM adm.SolicitudAprobacion s
    JOIN dbo.Persona ps ON ps.IdPersona = s.SolicitadoPor
    LEFT JOIN dbo.Persona pr ON pr.IdPersona = s.ResueltoPor
    WHERE s.IdSolicitud = @IdSolicitud;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   10. CONFIGURACIÓN GENERAL (CONFIGURACION:V/E). Los cambios de parámetros sensibles los aplica
   el Jefe General directamente o pasan por Aprobaciones
   ===================================================================================== */
CREATE OR ALTER PROCEDURE adm.sp_ObtenerInformacionHotel
AS
BEGIN
    SET NOCOUNT ON;
    SELECT i.NombreHotel, i.Telefono, i.Correo, i.Direccion, i.LogoArchivo, i.FechaModificacion,
           IIF(p.IdPersona IS NULL, NULL, CONCAT(p.Nombre, ' ', p.Apellidos)) AS ModificadoPor
    FROM adm.InformacionHotel i LEFT JOIN dbo.Persona p ON p.IdPersona = i.ModificadoPor
    WHERE i.IdInformacion = 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_GuardarInformacionHotel
    @NombreHotel VARCHAR(100), @Telefono VARCHAR(20) = NULL, @Correo VARCHAR(150) = NULL, @Direccion VARCHAR(300) = NULL,
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SET @NombreHotel = NULLIF(LTRIM(RTRIM(@NombreHotel)), '');
    IF @NombreHotel IS NULL THROW 50281, N'Indique el nombre del hotel.', 1;
    SET @Telefono = NULLIF(LTRIM(RTRIM(@Telefono)), '');
    SET @Correo = LOWER(NULLIF(LTRIM(RTRIM(@Correo)), ''));
    SET @Direccion = NULLIF(LTRIM(RTRIM(@Direccion)), '');
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.InformacionHotel WITH (UPDLOCK, HOLDLOCK)
        SET NombreHotel = @NombreHotel, Telefono = @Telefono, Correo = @Correo, Direccion = @Direccion,
            FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
        WHERE IdInformacion = 1;
        IF @@ROWCOUNT = 0
            INSERT adm.InformacionHotel(IdInformacion, NombreHotel, Telefono, Correo, Direccion, ModificadoPor)
            VALUES (1, @NombreHotel, @Telefono, @Correo, @Direccion, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Guarda el nombre del archivo del logotipo (la API valida y almacena el archivo). Devuelve el anterior
CREATE OR ALTER PROCEDURE adm.sp_GuardarLogoHotel @LogoArchivo VARCHAR(100), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Anterior VARCHAR(100);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF NOT EXISTS (SELECT 1 FROM adm.InformacionHotel WHERE IdInformacion = 1)
        THROW 50282, N'Guarde primero la información del hotel.', 1;
    SELECT @Anterior = LogoArchivo FROM adm.InformacionHotel WHERE IdInformacion = 1;
    UPDATE adm.InformacionHotel SET LogoArchivo = @LogoArchivo, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
    WHERE IdInformacion = 1;
    SELECT @Anterior AS LogoAnterior;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarParametros @IdUsuario INT, @Categoria VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT p.Clave, p.Valor, p.Descripcion, p.Categoria, p.Sensible, p.ValorMinimo, p.ValorMaximo,
           s.CodigoSolicitud AS SolicitudPendiente
    FROM dbo.Parametro p
    LEFT JOIN adm.SolicitudAprobacion s ON s.Tipo = 'CAMBIO_PARAMETRO' AND s.Referencia = p.Clave AND s.Estado = 'PENDIENTE'
    WHERE @Categoria IS NULL OR p.Categoria = @Categoria
    ORDER BY p.Categoria, p.Clave;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Parámetro no sensible (o cambiado por el Jefe General): se guarda y @IdSolicitud queda NULL.
-- Parámetro sensible cambiado por otro usuario: se crea la solicitud y el valor no cambia todavía
CREATE OR ALTER PROCEDURE adm.sp_ActualizarParametro
    @Clave VARCHAR(50), @Valor DECIMAL(18,4), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Actual DECIMAL(18,4), @Sensible BIT, @Min DECIMAL(18,4), @Max DECIMAL(18,4), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SELECT @Actual = Valor, @Sensible = Sensible, @Min = ValorMinimo, @Max = ValorMaximo FROM dbo.Parametro WHERE Clave = @Clave;
    IF @Actual IS NULL THROW 50283, N'El parámetro no existe.', 1;
    IF @Valor IS NULL OR @Valor < 0 OR (@Min IS NOT NULL AND @Valor < @Min) OR (@Max IS NOT NULL AND @Valor > @Max)
    BEGIN
        SET @msg = CONCAT(N'Valor fuera de rango para ', @Clave,
                          IIF(@Min IS NULL, N'', CONCAT(N' (mínimo ', FORMAT(@Min, '0.####'), N')')),
                          IIF(@Max IS NULL, N'', CONCAT(N' (máximo ', FORMAT(@Max, '0.####'), N')')), N'.');
        THROW 50284, @msg, 1;
    END
    IF @Valor = @Actual RETURN;
    BEGIN TRY
        BEGIN TRAN;
        IF @Sensible = 1 AND adm.fn_EsJefe(@IdUsuario) = 0
        BEGIN
            SET @Datos = (SELECT @Clave AS Clave, @Valor AS Valor, @Actual AS ValorAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            SET @Resumen = CONCAT('Parámetro ', @Clave, ': ', FORMAT(@Actual, '0.####'), ' -> ', FORMAT(@Valor, '0.####'));
            SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio registrado en Configuración general.');
            EXEC adm.sp_CrearSolicitud 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        END
        ELSE
            UPDATE dbo.Parametro SET Valor = @Valor WHERE Clave = @Clave;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarHorarios @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT s.Servicio, h.HoraApertura, h.HoraCierre, CAST(ISNULL(h.Activo, 0) AS BIT) AS Activo, h.FechaModificacion,
           adm.fn_ServicioAbierto(s.Servicio) AS AbiertoAhora
    FROM (VALUES ('RECEPCION'), ('RESTAURANTE'), ('COCTELERIA'), ('SERVICIO_HABITACION'), ('PISCINA'), ('PARQUEO')) s(Servicio)
    LEFT JOIN adm.HorarioServicio h ON h.Servicio = s.Servicio
    ORDER BY s.Servicio;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Activo = 0 quita la restricción de horario del servicio
CREATE OR ALTER PROCEDURE adm.sp_GuardarHorario
    @Servicio VARCHAR(20), @HoraApertura TIME(0), @HoraCierre TIME(0), @Activo BIT = 1, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @HoraApertura IS NULL OR @HoraCierre IS NULL OR @HoraApertura = @HoraCierre
        THROW 50285, N'Indique horas de apertura y cierre distintas.', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.HorarioServicio WITH (UPDLOCK, HOLDLOCK)
        SET HoraApertura = @HoraApertura, HoraCierre = @HoraCierre, Activo = @Activo,
            FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
        WHERE Servicio = @Servicio;
        IF @@ROWCOUNT = 0
            INSERT adm.HorarioServicio(Servicio, HoraApertura, HoraCierre, Activo, ModificadoPor)
            VALUES (@Servicio, @HoraApertura, @HoraCierre, @Activo, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarPreferenciasNotificacion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT t.Tipo, t.Descripcion, CAST(ISNULL(p.Activa, 1) AS BIT) AS Activa, p.FechaModificacion
    FROM (VALUES ('RESERVA_CREADA', 'Reservación registrada'), ('RESERVA_CONFIRMADA', 'Anticipo recibido / reservación confirmada'),
                 ('RESERVA_CANCELADA', 'Reservación cancelada'), ('RESERVA_EXPIRADA', 'Reservación expirada sin anticipo'),
                 ('CAMBIO_RESERVA', 'Cambios en la reservación'), ('ABONO_VENCIDO', 'Abono vencido')) t(Tipo, Descripcion)
    LEFT JOIN adm.PreferenciaNotificacion p ON p.Tipo = t.Tipo
    ORDER BY t.Tipo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Recuperación de contraseña y comprobantes electrónicos no se pueden desactivar (el CHECK lo impide)
CREATE OR ALTER PROCEDURE adm.sp_GuardarPreferenciaNotificacion @Tipo VARCHAR(30), @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @Tipo NOT IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO')
        THROW 50286, N'Ese tipo de correo no se puede desactivar (seguridad o comprobantes electrónicos).', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.PreferenciaNotificacion WITH (UPDLOCK, HOLDLOCK)
        SET Activa = @Activa, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario WHERE Tipo = @Tipo;
        IF @@ROWCOUNT = 0
            INSERT adm.PreferenciaNotificacion(Tipo, Activa, ModificadoPor) VALUES (@Tipo, @Activa, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   11. COTIZACIONES: propuesta de precio. NO bloquea habitaciones ni garantiza disponibilidad.
   Convertirla en reservación usa res.sp_CrearReserva (vuelve a verificar disponibilidad y tarifas
   vigentes, aplica el bloqueo temporal y el anticipo). Estado "VENCIDA" se calcula por la fecha
   ===================================================================================== */
IF OBJECT_ID('res.Cotizacion', 'U') IS NULL
BEGIN
    CREATE TABLE res.Cotizacion(
        IdCotizacion       INT IDENTITY(1,1) CONSTRAINT PK_Cotizacion PRIMARY KEY,
        CodigoCotizacion   AS ('COT-' + RIGHT('0000000' + CAST(IdCotizacion AS VARCHAR(10)), 7)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        IdCliente          INT NULL CONSTRAINT FK_Cotizacion_Cliente REFERENCES res.Cliente(IdCliente),
        NombreCliente      VARCHAR(160) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Telefono           VARCHAR(20) COLLATE Modern_Spanish_CI_AS NULL,
        Correo             VARCHAR(150) COLLATE Modern_Spanish_CI_AS NULL CONSTRAINT CK_Cotizacion_Correo CHECK (Correo IS NULL OR Correo LIKE '%_@_%._%'),
        FechaEntrada       DATE NOT NULL,
        FechaSalida        DATE NOT NULL,
        IdDescuento        INT NULL CONSTRAINT FK_Cotizacion_Descuento REFERENCES res.Descuento(IdDescuento),
        Subtotal           DECIMAL(12,2) NOT NULL,     -- hospedaje con ajuste de temporada
        MontoDescuento     DECIMAL(12,2) NOT NULL,
        SubtotalServicios  DECIMAL(12,2) NOT NULL,
        CargoServicio      DECIMAL(12,2) NOT NULL,
        MontoImpuesto      DECIMAL(12,2) NOT NULL,
        Total              DECIMAL(12,2) NOT NULL,
        PorcentajeAnticipo DECIMAL(5,2)  NOT NULL,
        Anticipo           DECIMAL(12,2) NOT NULL,     -- sobre el hospedaje, igual que la reservación
        Estado             VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Cotizacion_Estado DEFAULT 'PENDIENTE'
                           CONSTRAINT CK_Cotizacion_Estado CHECK (Estado IN ('PENDIENTE','ACEPTADA','RECHAZADA')),
        FechaVencimiento   DATE NOT NULL,
        IdReserva          INT NULL CONSTRAINT FK_Cotizacion_Reserva REFERENCES res.Reserva(IdReserva),
        Observaciones      VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        MotivoRechazo      VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        CreadoPor          INT NOT NULL CONSTRAINT FK_Cotizacion_Creador REFERENCES seg.Usuario(IdUsuario),
        FechaCreacion      DATETIME2(0) NOT NULL CONSTRAINT DF_Cotizacion_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor      INT NULL CONSTRAINT FK_Cotizacion_Modifica REFERENCES seg.Usuario(IdUsuario),
        FechaModificacion  DATETIME2(0) NULL,
        RowVer             ROWVERSION,
        CONSTRAINT CK_Cotizacion_Fechas  CHECK (FechaSalida > FechaEntrada),
        CONSTRAINT CK_Cotizacion_Montos  CHECK (Subtotal >= 0 AND MontoDescuento >= 0 AND SubtotalServicios >= 0 AND CargoServicio >= 0
                                               AND MontoImpuesto >= 0 AND Total >= 0 AND Anticipo >= 0),
        CONSTRAINT CK_Cotizacion_Aceptada CHECK ((Estado = 'ACEPTADA' AND IdReserva IS NOT NULL) OR (Estado <> 'ACEPTADA' AND IdReserva IS NULL)),
        CONSTRAINT CK_Cotizacion_Rechazo  CHECK (Estado <> 'RECHAZADA' OR MotivoRechazo IS NOT NULL));
    CREATE UNIQUE INDEX UX_Cotizacion_Reserva ON res.Cotizacion(IdReserva) WHERE IdReserva IS NOT NULL;
    CREATE INDEX IX_Cotizacion_Estado ON res.Cotizacion(Estado, FechaVencimiento);
    CREATE INDEX IX_Cotizacion_Fecha ON res.Cotizacion(FechaCreacion);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('res.CotizacionHabitacion', 'U') IS NULL
    CREATE TABLE res.CotizacionHabitacion(
        IdLinea             INT IDENTITY(1,1) CONSTRAINT PK_CotizacionHabitacion PRIMARY KEY,
        IdCotizacion        INT NOT NULL CONSTRAINT FK_CotizacionHab_Cotizacion REFERENCES res.Cotizacion(IdCotizacion),
        IdTipoHabitacion    INT NOT NULL CONSTRAINT FK_CotizacionHab_Tipo REFERENCES hab.TipoHabitacion(IdTipoHabitacion),
        Cantidad            TINYINT NOT NULL CONSTRAINT CK_CotizacionHab_Cantidad CHECK (Cantidad BETWEEN 1 AND 20),
        Adultos             TINYINT NOT NULL,          -- por habitación
        Ninos               TINYINT NOT NULL,
        Noches              SMALLINT NOT NULL,
        PrecioNochePromedio DECIMAL(12,2) NOT NULL,
        Subtotal            DECIMAL(12,2) NOT NULL,    -- todas las habitaciones de la línea
        CONSTRAINT CK_CotizacionHab_Personas CHECK (Adultos >= 1 AND Adultos + Ninos <= 8));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('res.CotizacionServicio', 'U') IS NULL
    CREATE TABLE res.CotizacionServicio(
        IdCotizacionServicio INT IDENTITY(1,1) CONSTRAINT PK_CotizacionServicio PRIMARY KEY,
        IdCotizacion         INT NOT NULL CONSTRAINT FK_CotizacionServ_Cotizacion REFERENCES res.Cotizacion(IdCotizacion),
        IdProducto           INT NOT NULL CONSTRAINT FK_CotizacionServ_Producto REFERENCES coc.ProductoMenu(IdProducto),
        Cantidad             SMALLINT NOT NULL CONSTRAINT CK_CotizacionServ_Cantidad CHECK (Cantidad BETWEEN 1 AND 500),
        PrecioUnitario       DECIMAL(12,2) NOT NULL,
        Subtotal             AS (CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) PERSISTED,
        CONSTRAINT UQ_CotizacionServicio UNIQUE (IdCotizacion, IdProducto));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Calcula (@SoloCalcular = 1: devuelve resumen, habitaciones y servicios sin guardar) o guarda una cotización.
-- @Habitaciones (JSON): [{"IdTipoHabitacion":2,"Cantidad":1,"Adultos":2,"Ninos":1}]   (personas por habitación)
-- @Servicios    (JSON): [{"IdProducto":5,"Cantidad":2}]
CREATE OR ALTER PROCEDURE res.sp_GuardarCotizacion
    @IdCotizacion INT = NULL, @IdCliente INT = NULL, @NombreCliente VARCHAR(160) = NULL, @Telefono VARCHAR(20) = NULL,
    @Correo VARCHAR(150) = NULL, @FechaEntrada DATE, @FechaSalida DATE, @Habitaciones VARCHAR(MAX), @Servicios VARCHAR(MAX) = NULL,
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @SoloCalcular BIT = 0, @IdUsuario INT,
    @IdCotizacionGuardada INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Lin TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdTipoHabitacion INT, Cantidad INT, Adultos INT, Ninos INT,
                        Noches INT NULL, Monto DECIMAL(12,2) NULL);
    DECLARE @Serv TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL, PrecioUnitario DECIMAL(12,2) NULL);
    DECLARE @Noches INT = DATEDIFF(DAY, @FechaEntrada, @FechaSalida), @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT,
            @Sub DECIMAL(12,2), @Desc DECIMAL(12,2), @SubServ DECIMAL(12,2), @Cargo DECIMAL(12,2), @Imp DECIMAL(12,2),
            @Total DECIMAL(12,2), @PctAnt DECIMAL(5,2) = dbo.fn_Param('PCT_ANTICIPO'), @Anticipo DECIMAL(12,2),
            @IVA DECIMAL(9,4) = dbo.fn_Param('PCT_IVA'), @PctServ DECIMAL(9,4) = dbo.fn_Param('PCT_SERVICIO'),
            @Vence DATE, @EstadoActual VARCHAR(10);

    IF @IdCotizacion IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'C';
    ELSE EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;

    -- Cliente: registrado (se toman sus datos) o prospecto con nombre y contacto
    IF @IdCliente IS NOT NULL
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
            THROW 50005, N'Cliente inexistente o inactivo.', 1;
        SELECT @NombreCliente = ISNULL(NULLIF(LTRIM(RTRIM(@NombreCliente)), ''), CONCAT(Nombre, ' ', Apellidos)),
               @Telefono = ISNULL(NULLIF(LTRIM(RTRIM(@Telefono)), ''), Telefono),
               @Correo = ISNULL(NULLIF(LTRIM(RTRIM(@Correo)), ''), Correo)
        FROM dbo.Persona WHERE IdPersona = @IdCliente;
    END
    SET @NombreCliente = NULLIF(LTRIM(RTRIM(@NombreCliente)), '');
    SET @Telefono = NULLIF(LTRIM(RTRIM(@Telefono)), '');
    SET @Correo = LOWER(NULLIF(LTRIM(RTRIM(@Correo)), ''));
    IF @NombreCliente IS NULL THROW 50296, N'Indique el nombre del cliente.', 1;

    -- Habitaciones
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50291, N'Agregue al menos un tipo de habitación.', 1;
    INSERT @Lin(IdTipoHabitacion, Cantidad, Adultos, Ninos)
    SELECT IdTipoHabitacion, ISNULL(Cantidad, 1), Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdTipoHabitacion INT, Cantidad INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Lin) OR (SELECT COUNT(*) FROM @Lin) > 20 THROW 50291, N'Agregue entre 1 y 20 líneas de habitaciones.', 1;
    IF EXISTS (SELECT 1 FROM @Lin WHERE Cantidad NOT BETWEEN 1 AND 20 OR Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50292, N'Cada línea necesita de 1 a 20 habitaciones, al menos un adulto y máximo 8 personas por habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Lin l LEFT JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion
               WHERE t.IdTipoHabitacion IS NULL OR t.Activo = 0 OR l.Adultos + l.Ninos > t.CapacidadMaxima)
        THROW 50293, N'Un tipo de habitación no existe, está inactivo o no admite esa cantidad de personas.', 1;
    UPDATE @Lin SET Noches = @Noches,
                    Monto = hab.fn_CotizarHospedaje(IdTipoHabitacion, @FechaEntrada, @FechaSalida, Adultos + Ninos) * Cantidad;

    -- Servicios adicionales (productos del menú a precio vigente)
    IF @Servicios IS NOT NULL AND LTRIM(RTRIM(@Servicios)) NOT IN ('', '[]')
    BEGIN
        IF ISJSON(@Servicios) = 0 THROW 50298, N'Detalle de servicios inválido.', 1;
        INSERT @Serv(IdProducto, Cantidad)
        SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Servicios) WITH (IdProducto INT, Cantidad INT)
        WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
        IF EXISTS (SELECT 1 FROM @Serv WHERE Cantidad NOT BETWEEN 1 AND 500)
            THROW 50298, N'La cantidad de cada servicio debe estar entre 1 y 500.', 1;
        UPDATE s SET PrecioUnitario = p.Precio FROM @Serv s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto;
        IF EXISTS (SELECT 1 FROM @Serv WHERE PrecioUnitario IS NULL) THROW 50259, N'El producto no existe.', 1;
    END

    -- Descuento: código promocional y/o cliente frecuente, el que más rebaje (igual que la reservación)
    SELECT @Sub = ISNULL(SUM(Monto), 0) FROM @Lin;
    IF NULLIF(LTRIM(RTRIM(@CodigoDescuento)), '') IS NOT NULL
    BEGIN
        SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = LTRIM(RTRIM(@CodigoDescuento)) AND Clase = 'PROMOCION';
        IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
            THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
    END
    IF @IdCliente IS NOT NULL
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
    SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                       WHEN @IdDescFrec IS NULL THEN @IdDescCodigo
                       WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                       ELSE @IdDescCodigo END;

    SET @Desc = ISNULL(res.fn_MontoDescuento(@IdDesc, @Sub), 0);
    SELECT @SubServ = ISNULL(SUM(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))), 0) FROM @Serv;
    SET @Cargo = ROUND(@SubServ * @PctServ / 100, 2);
    SET @Imp = ROUND((@Sub - @Desc) * @IVA / 100, 2) + ROUND(@SubServ * @IVA / 100, 2);
    SET @Total = @Sub - @Desc + @SubServ + @Cargo + @Imp;
    SET @Anticipo = ROUND((@Sub - @Desc + ROUND((@Sub - @Desc) * @IVA / 100, 2)) * @PctAnt / 100, 2);
    SET @Vence = DATEADD(DAY, CAST(ISNULL(dbo.fn_Param('DIAS_VIGENCIA_COTIZACION'), 7) AS INT), CAST(SYSDATETIME() AS DATE));
    IF @Vence > @FechaEntrada SET @Vence = @FechaEntrada;

    IF @SoloCalcular = 1
    BEGIN
        SELECT @Noches AS Noches, (SELECT SUM(Cantidad * Adultos) FROM @Lin) AS Adultos, (SELECT SUM(Cantidad * Ninos) FROM @Lin) AS Ninos,
               (SELECT SUM(Cantidad) FROM @Lin) AS Habitaciones, @Sub AS Subtotal, d.Nombre AS Descuento, @Desc AS MontoDescuento,
               @SubServ AS SubtotalServicios, @Cargo AS CargoServicio, @Imp AS MontoImpuesto, @Total AS Total,
               @PctAnt AS PorcentajeAnticipo, @Anticipo AS Anticipo, @Vence AS FechaVencimiento
        FROM (SELECT 1 AS x) u LEFT JOIN res.Descuento d ON d.IdDescuento = @IdDesc;
        SELECT l.IdTipoHabitacion, t.Nombre AS TipoHabitacion, CAST(l.Cantidad AS TINYINT) AS Cantidad, CAST(l.Adultos AS TINYINT) AS Adultos,
               CAST(l.Ninos AS TINYINT) AS Ninos, CAST(l.Noches AS SMALLINT) AS Noches,
               CAST(ROUND(l.Monto / l.Cantidad / NULLIF(l.Noches, 0), 2) AS DECIMAL(12,2)) AS PrecioNochePromedio, l.Monto AS Subtotal,
               (SELECT COUNT(*) FROM hab.Habitacion h WHERE h.IdTipoHabitacion = l.IdTipoHabitacion AND h.Activa = 1
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1) AS DisponiblesAhora
        FROM @Lin l JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion ORDER BY l.Fila;
        SELECT s.IdProducto, p.Nombre AS Producto, CAST(s.Cantidad AS SMALLINT) AS Cantidad, s.PrecioUnitario,
               CAST(s.Cantidad * s.PrecioUnitario AS DECIMAL(12,2)) AS Subtotal
        FROM @Serv s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto ORDER BY p.Nombre;
        RETURN;
    END

    BEGIN TRY
        BEGIN TRAN;
        IF @IdCotizacion IS NULL
        BEGIN
            INSERT res.Cotizacion(IdCliente, NombreCliente, Telefono, Correo, FechaEntrada, FechaSalida, IdDescuento, Subtotal, MontoDescuento,
                                  SubtotalServicios, CargoServicio, MontoImpuesto, Total, PorcentajeAnticipo, Anticipo, FechaVencimiento,
                                  Observaciones, CreadoPor)
            VALUES (@IdCliente, @NombreCliente, @Telefono, @Correo, @FechaEntrada, @FechaSalida, @IdDesc, @Sub, @Desc,
                    @SubServ, @Cargo, @Imp, @Total, @PctAnt, @Anticipo, @Vence, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
            SET @IdCotizacionGuardada = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            SELECT @EstadoActual = Estado FROM res.Cotizacion WITH (UPDLOCK, HOLDLOCK) WHERE IdCotizacion = @IdCotizacion;
            IF @EstadoActual IS NULL THROW 50290, N'La cotización no existe.', 1;
            IF @EstadoActual <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada: no se puede editar.', 1;
            -- Editar recalcula precios vigentes y renueva la vigencia
            UPDATE res.Cotizacion
            SET IdCliente = @IdCliente, NombreCliente = @NombreCliente, Telefono = @Telefono, Correo = @Correo,
                FechaEntrada = @FechaEntrada, FechaSalida = @FechaSalida, IdDescuento = @IdDesc, Subtotal = @Sub,
                MontoDescuento = @Desc, SubtotalServicios = @SubServ, CargoServicio = @Cargo, MontoImpuesto = @Imp, Total = @Total,
                PorcentajeAnticipo = @PctAnt, Anticipo = @Anticipo, FechaVencimiento = @Vence,
                Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), ''), ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
            WHERE IdCotizacion = @IdCotizacion;
            DELETE FROM res.CotizacionHabitacion WHERE IdCotizacion = @IdCotizacion;   -- líneas de la propuesta, no reservaciones
            DELETE FROM res.CotizacionServicio WHERE IdCotizacion = @IdCotizacion;
            SET @IdCotizacionGuardada = @IdCotizacion;
        END
        INSERT res.CotizacionHabitacion(IdCotizacion, IdTipoHabitacion, Cantidad, Adultos, Ninos, Noches, PrecioNochePromedio, Subtotal)
        SELECT @IdCotizacionGuardada, IdTipoHabitacion, Cantidad, Adultos, Ninos, Noches,
               CAST(ROUND(Monto / Cantidad / NULLIF(Noches, 0), 2) AS DECIMAL(12,2)), Monto
        FROM @Lin ORDER BY Fila;
        INSERT res.CotizacionServicio(IdCotizacion, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdCotizacionGuardada, IdProducto, Cantidad, PrecioUnitario FROM @Serv;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_RechazarCotizacion @IdCotizacion INT, @Motivo VARCHAR(300), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50297, N'Indique el motivo del rechazo.', 1;
    UPDATE res.Cotizacion SET Estado = 'RECHAZADA', MotivoRechazo = @Motivo, ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
    WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM res.Cotizacion WHERE IdCotizacion = @IdCotizacion) THROW 50290, N'La cotización no existe.', 1;
        THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- El cliente acepta: se crea la reservación por el proceso normal (PENDIENTE, bloqueo temporal y anticipo).
-- Si ya no hay disponibilidad, res.sp_CrearReserva lo rechaza y la cotización sigue PENDIENTE
CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- EstadoVigente: PENDIENTE con fecha de vencimiento pasada = VENCIDA
CREATE OR ALTER PROCEDURE res.sp_PanelCotizaciones @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SELECT COUNT(*) AS Creadas,
           ISNULL(SUM(IIF(Estado = 'PENDIENTE' AND FechaVencimiento >= @Hoy, 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(Estado = 'ACEPTADA', 1, 0)), 0) AS Aceptadas,
           ISNULL(SUM(IIF(Estado = 'PENDIENTE' AND FechaVencimiento < @Hoy, 1, 0)), 0) AS Vencidas,
           ISNULL(SUM(IIF(Estado = 'RECHAZADA', 1, 0)), 0) AS Rechazadas,
           ISNULL(SUM(IIF(FechaCreacion >= DATEFROMPARTS(YEAR(@Hoy), MONTH(@Hoy), 1), 1, 0)), 0) AS CreadasEsteMes
    FROM res.Cotizacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ListarCotizaciones
    @IdUsuario INT, @Estado VARCHAR(10) = NULL, @Texto VARCHAR(60) = NULL, @Desde DATE = NULL, @Hasta DATE = NULL,
    @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT COUNT(*) OVER () AS TotalFilas, c.IdCotizacion, c.CodigoCotizacion, c.IdCliente, c.NombreCliente, c.Telefono, c.Correo,
           c.FechaCreacion, c.FechaEntrada, c.FechaSalida, c.Total, c.Anticipo, c.Estado,
           IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) AS EstadoVigente,
           c.FechaVencimiento, c.IdReserva, r.CodigoReserva, CONCAT(p.Nombre, ' ', p.Apellidos) AS CreadoPor
    FROM res.Cotizacion c
    LEFT JOIN res.Reserva r ON r.IdReserva = c.IdReserva
    JOIN dbo.Persona p ON p.IdPersona = c.CreadoPor
    WHERE (@Estado IS NULL OR IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) = @Estado)
      AND (@Texto IS NULL OR c.CodigoCotizacion LIKE CONCAT('%', @Texto, '%') OR c.NombreCliente LIKE CONCAT('%', @Texto, '%')
           OR c.Correo LIKE CONCAT('%', @Texto, '%') OR c.Telefono LIKE CONCAT('%', @Texto, '%'))
      AND (@Desde IS NULL OR c.FechaCreacion >= @Desde)
      AND (@Hasta IS NULL OR c.FechaCreacion < DATEADD(DAY, 1, @Hasta))
    ORDER BY c.FechaCreacion DESC, c.IdCotizacion DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle (para ver y para el PDF): encabezado, habitaciones y servicios (tres resultados)
CREATE OR ALTER PROCEDURE res.sp_ObtenerCotizacion @IdCotizacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE), @Entrada DATE, @Salida DATE;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SELECT @Entrada = FechaEntrada, @Salida = FechaSalida FROM res.Cotizacion WHERE IdCotizacion = @IdCotizacion;
    IF @Entrada IS NULL THROW 50290, N'La cotización no existe.', 1;
    SELECT c.IdCotizacion, c.CodigoCotizacion, c.IdCliente, c.NombreCliente, c.Telefono, c.Correo, c.FechaEntrada, c.FechaSalida,
           DATEDIFF(DAY, c.FechaEntrada, c.FechaSalida) AS Noches,
           (SELECT SUM(Cantidad * Adultos) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Adultos,
           (SELECT SUM(Cantidad * Ninos) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Ninos,
           (SELECT SUM(Cantidad) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Habitaciones,
           c.Subtotal, d.Nombre AS Descuento, c.MontoDescuento, c.SubtotalServicios, c.CargoServicio, c.MontoImpuesto, c.Total,
           c.PorcentajeAnticipo, c.Anticipo, c.Estado,
           IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) AS EstadoVigente,
           c.FechaVencimiento, c.IdReserva, r.CodigoReserva, c.Observaciones, c.MotivoRechazo,
           CONCAT(p.Nombre, ' ', p.Apellidos) AS CreadoPor, c.FechaCreacion, c.FechaModificacion
    FROM res.Cotizacion c
    LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento
    LEFT JOIN res.Reserva r ON r.IdReserva = c.IdReserva
    JOIN dbo.Persona p ON p.IdPersona = c.CreadoPor
    WHERE c.IdCotizacion = @IdCotizacion;
    SELECT l.IdTipoHabitacion, t.Nombre AS TipoHabitacion, l.Cantidad, l.Adultos, l.Ninos, l.Noches, l.PrecioNochePromedio, l.Subtotal,
           (SELECT COUNT(*) FROM hab.Habitacion h WHERE h.IdTipoHabitacion = l.IdTipoHabitacion AND h.Activa = 1
              AND res.fn_HabitacionDisponible(h.IdHabitacion, @Entrada, @Salida, NULL) = 1) AS DisponiblesAhora
    FROM res.CotizacionHabitacion l JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion
    WHERE l.IdCotizacion = @IdCotizacion ORDER BY l.IdLinea;
    SELECT s.IdProducto, p.Nombre AS Producto, s.Cantidad, s.PrecioUnitario, s.Subtotal
    FROM res.CotizacionServicio s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto
    WHERE s.IdCotizacion = @IdCotizacion ORDER BY p.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   12. PERMISOS DE rol_api SOBRE LO NUEVO (no cambia ningún permiso existente)
   - adm: solo EXECUTE; lecturas y escrituras únicamente por procedimientos.
   - Tablas nuevas en hab/res/coc: heredan SELECT de esquema y DENY DELETE; no tienen INSERT/UPDATE
     directo, se escriben solo por procedimientos.
   ===================================================================================== */
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    GRANT EXECUTE ON SCHEMA::adm TO rol_api;
    DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::adm TO rol_api;
    DENY EXECUTE ON adm.sp_CrearSolicitud TO rol_api;       -- internos: solo los llaman otros procedimientos
    DENY EXECUTE ON adm.sp_EjecutarSolicitud TO rol_api;
    DENY EXECUTE ON coc.sp_AvanzarPedidoBar TO rol_api;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   13. VERIFICACIÓN, VERSIÓN Y CONFIRMACIÓN
   ===================================================================================== */
DECLARE @faltan NVARCHAR(MAX) = (
    SELECT STRING_AGG(v.Nombre, ', ') FROM (VALUES
        ('adm.SolicitudAprobacion'), ('adm.InformacionHotel'), ('adm.HorarioServicio'), ('adm.PreferenciaNotificacion'),
        ('hab.EspacioParqueo'), ('hab.EstanciaParqueo'), ('hab.IncidenteParqueo'), ('hab.Limpieza'),
        ('hab.SolicitudMantenimiento'), ('hab.NotaMantenimiento'), ('coc.PreparacionBar'),
        ('res.Cotizacion'), ('res.CotizacionHabitacion'), ('res.CotizacionServicio'),
        ('adm.sp_ResolverSolicitud'), ('adm.sp_EjecutarSolicitud'), ('adm.sp_CrearSolicitud'), ('adm.sp_ActualizarParametro'),
        ('hab.sp_RegistrarEntradaParqueo'), ('hab.sp_RegistrarSalidaParqueo'), ('hab.sp_IniciarLimpieza'), ('hab.sp_FinalizarLimpieza'),
        ('hab.sp_ReportarMantenimiento'), ('hab.sp_FinalizarReparacion'), ('coc.sp_IniciarPreparacionBar'), ('coc.sp_MarcarListoBar'),
        ('res.sp_GuardarCotizacion'), ('res.sp_ConvertirCotizacion'), ('rh.trg_Empleado_Salario'), ('adm.trg_SolicitudAprobacion_Control'),
        ('dbo.trg_ColaCorreo_Preferencias')) v(Nombre)
    WHERE OBJECT_ID(v.Nombre) IS NULL);
IF @faltan IS NOT NULL
BEGIN
    DECLARE @m1 NVARCHAR(MAX) = CONCAT(N'012 incompleta, no se confirma. Faltan: ', @faltan);
    THROW 51210, @m1, 1;
END
IF COL_LENGTH('coc.Pedido', 'Destino') IS NULL OR COL_LENGTH('coc.CategoriaMenu', 'Area') IS NULL OR COL_LENGTH('dbo.Parametro', 'Sensible') IS NULL
    THROW 51211, N'012 incompleta: faltan columnas nuevas.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('res.sp_CancelarReserva') AND name = '@IdSolicitudAprobacion')
   OR NOT EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('coc.sp_CrearPedido') AND name = '@SoloBar')
    THROW 51212, N'012 incompleta: los procedimientos ampliados no tienen sus parámetros nuevos.', 1;
IF (SELECT COUNT(*) FROM seg.Modulo WHERE Codigo IN ('PARQUEO','LIMPIEZA','MANTENIMIENTO','COCTELERIA','APROBACIONES','CONFIGURACION','COTIZACIONES')) <> 7
   OR (SELECT COUNT(*) FROM seg.Rol WHERE Codigo IN ('PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')) <> 4
    THROW 51213, N'012 incompleta: faltan módulos o roles.', 1;
-- Ningún dato existente cambió (conteos y huellas de precios, salarios y parámetros)
IF EXISTS (SELECT 1 FROM #Control012 c
           WHERE c.Habitaciones <> (SELECT COUNT(*) FROM hab.Habitacion) OR c.Reservas <> (SELECT COUNT(*) FROM res.Reserva)
              OR c.Pagos <> (SELECT COUNT(*) FROM res.Pago) OR c.Facturas <> (SELECT COUNT(*) FROM fac.Factura)
              OR c.Empleados <> (SELECT COUNT(*) FROM rh.Empleado) OR c.Usuarios <> (SELECT COUNT(*) FROM seg.Usuario)
              OR c.UsuarioRoles <> (SELECT COUNT(*) FROM seg.UsuarioRol) OR c.Pedidos <> (SELECT COUNT(*) FROM coc.Pedido)
              OR ISNULL(c.HuellaTarifas, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdTipoHabitacion, PrecioNoche, PrecioPersonaExtra)) FROM hab.TipoHabitacion), 0)
              OR ISNULL(c.HuellaSalarios, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdEmpleado, TipoSalario, MontoSalario)) FROM rh.Empleado), 0)
              OR ISNULL(c.HuellaPrecios, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdProducto, Precio)) FROM coc.ProductoMenu), 0)
              OR ISNULL(c.HuellaParametros, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(Clave, Valor)) FROM dbo.Parametro
                                                          WHERE Clave IN (SELECT Clave FROM #Parametros012)), 0))
    THROW 51214, N'012 se detuvo: cambió un dato existente que debía conservarse.', 1;

INSERT dbo.VersionEsquema(Version, Nombre)
VALUES (12, N'Parqueo, limpieza, mantenimiento, coctelería, aprobaciones, configuración general y cotizaciones');
COMMIT;
PRINT N'012 aplicada y confirmada.';
GO
SET NOEXEC OFF;
GO
