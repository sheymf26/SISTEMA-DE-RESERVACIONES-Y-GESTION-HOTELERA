-- Integración aditiva con los commits 0cbd573 y fa4d644.
-- No ejecutar 004/005 antiguas en una instalación nueva: esta actualización incorpora sus ampliaciones vigentes.
-- Precondición: respaldo verificado. Para una base nueva usar el SQL aprobado y luego 001 + 008.
USE HotelDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRAN;
 DECLARE @bloqueo INT;
 EXEC @bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
 IF @bloqueo<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
 IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL OR OBJECT_ID('hab.HabitacionFoto','U') IS NULL
  THROW 50903,N'Aplique primero la actualización 001.',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=8)
 BEGIN
  -- Solo campos ausentes de la versión local antigua; los datos desconocidos quedan NULL.
  IF COL_LENGTH('hab.TipoHabitacion','CantidadCamas') IS NULL ALTER TABLE hab.TipoHabitacion ADD CantidadCamas TINYINT NULL;
  IF COL_LENGTH('hab.TipoHabitacion','TipoCama') IS NULL ALTER TABLE hab.TipoHabitacion ADD TipoCama VARCHAR(12) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','MetrosCuadrados') IS NULL ALTER TABLE hab.TipoHabitacion ADD MetrosCuadrados DECIMAL(6,2) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','CodigoCabys') IS NULL ALTER TABLE hab.TipoHabitacion ADD CodigoCabys CHAR(13) NULL;
  IF OBJECT_ID('hab.Amenidad','U') IS NULL CREATE TABLE hab.Amenidad(IdAmenidad INT IDENTITY PRIMARY KEY,Codigo VARCHAR(30) NOT NULL UNIQUE,Nombre NVARCHAR(60) NOT NULL,Descripcion NVARCHAR(200),Activa BIT NOT NULL DEFAULT 1);
  IF OBJECT_ID('hab.TipoHabitacionAmenidad','U') IS NULL CREATE TABLE hab.TipoHabitacionAmenidad(IdTipoHabitacionAmenidad INT IDENTITY PRIMARY KEY,IdTipoHabitacion INT NOT NULL REFERENCES hab.TipoHabitacion(IdTipoHabitacion),IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),UNIQUE(IdTipoHabitacion,IdAmenidad));
  IF OBJECT_ID('hab.HabitacionAmenidad','U') IS NULL CREATE TABLE hab.HabitacionAmenidad(IdHabitacionAmenidad INT IDENTITY PRIMARY KEY,IdHabitacion INT NOT NULL REFERENCES hab.Habitacion(IdHabitacion),IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),UNIQUE(IdHabitacion,IdAmenidad));
  IF COL_LENGTH('seg.Rol','Ambito') IS NULL
  BEGIN
   EXEC(N'ALTER TABLE seg.Rol ADD Ambito VARCHAR(7) NULL');
   EXEC(N'UPDATE seg.Rol SET Ambito=CASE WHEN Codigo=''CLIENTE'' THEN ''APP'' ELSE ''SISTEMA'' END');
   EXEC(N'ALTER TABLE seg.Rol ALTER COLUMN Ambito VARCHAR(7) NOT NULL');
  END;
  IF COL_LENGTH('seg.Rol','NivelAutoridad') IS NULL EXEC(N'ALTER TABLE seg.Rol ADD NivelAutoridad INT NOT NULL DEFAULT 0');
  EXEC(N'UPDATE seg.Rol SET NivelAutoridad=50 WHERE Codigo=''ADMIN'';
   IF NOT EXISTS(SELECT 1 FROM seg.Rol WHERE Codigo=''JEFE'') INSERT seg.Rol(Codigo,Nombre,Ambito,NivelAutoridad) VALUES(''JEFE'',N''Jefe General'',''SISTEMA'',100);
   UPDATE seg.Rol SET NivelAutoridad=100 WHERE Codigo=''JEFE'';');
  INSERT seg.RolModulo(IdRol,IdModulo,PuedeVer,PuedeCrear,PuedeEditar,PuedeAnular)
  SELECT r.IdRol,m.IdModulo,1,1,1,1 FROM seg.Rol r CROSS JOIN seg.Modulo m WHERE r.Codigo='JEFE' AND NOT EXISTS(SELECT 1 FROM seg.RolModulo x WHERE x.IdRol=r.IdRol AND x.IdModulo=m.IdModulo);
  IF OBJECT_ID('seg.UsuarioFoto','U') IS NULL CREATE TABLE seg.UsuarioFoto(IdUsuario INT PRIMARY KEY REFERENCES seg.Usuario(IdUsuario),RutaArchivo VARCHAR(100) NOT NULL UNIQUE,FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  IF OBJECT_ID('seg.Aprovisionamiento','U') IS NULL CREATE TABLE seg.Aprovisionamiento(Clave VARCHAR(50) PRIMARY KEY,IdUsuario INT NOT NULL REFERENCES seg.Usuario(IdUsuario),FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  INSERT seg.Aprovisionamiento(Clave,IdUsuario) SELECT TOP(1) 'JEFE_INICIAL',ur.IdUsuario FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE r.Codigo='JEFE' AND NOT EXISTS(SELECT 1 FROM seg.Aprovisionamiento WHERE Clave='JEFE_INICIAL') ORDER BY ur.IdUsuario;
  IF OBJECT_ID(N'seg.sp_ObtenerEstadoSesion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerEstadoSesion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SecurityStamp, Activo FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END';

  IF OBJECT_ID(N'seg.sp_ObtenerUsuario',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerUsuario @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Login VARCHAR(150) = (SELECT NombreUsuario FROM seg.Usuario WHERE IdUsuario = @IdUsuario);
    EXEC seg.sp_ObtenerUsuarioLogin @Login;      -- con NULL devuelve el conjunto vacío
END';

  IF OBJECT_ID(N'seg.sp_CambiarPassword',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarPassword @IdUsuario INT, @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seg.Usuario SET PasswordHash = @PasswordHash, DebeCambiarPassword = 0
    WHERE IdUsuario = @IdUsuario AND Activo = 1;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_ExigirCambioPassword',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ExigirCambioPassword @IdUsuarioAdmin INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''C'';
    UPDATE seg.Usuario SET DebeCambiarPassword = 1 WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_CambiarEstadoUsuario',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarEstadoUsuario @IdUsuarioAdmin INT, @IdUsuario INT, @Activo BIT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''E'';
    IF @IdUsuarioAdmin = @IdUsuario AND @Activo = 0 THROW 50109, N''Un usuario no puede desactivarse a sí mismo.'', 1;
    UPDATE seg.Usuario SET Activo = @Activo WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_HayAdministrador',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_HayAdministrador
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                            JOIN seg.Usuario u ON u.IdUsuario = ur.IdUsuario
                            WHERE r.Codigo = ''ADMIN'' AND u.Activo = 1), 1, 0) AS BIT) AS HayAdministrador;
END';

  IF OBJECT_ID(N'seg.sp_ExisteRol',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ExisteRol @CodigoRol VARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.Rol WHERE Codigo = @CodigoRol AND Activo = 1), 1, 0) AS BIT) AS Existe;
END';

  IF OBJECT_ID(N'seg.sp_ListarRoles',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarRoles @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''V'';
    SELECT r.Codigo, r.Nombre, r.Ambito, r.Activo, m.Codigo AS Modulo, m.Nombre AS NombreModulo,
           rm.PuedeVer, rm.PuedeCrear, rm.PuedeEditar, rm.PuedeAnular
    FROM seg.Rol r
    LEFT JOIN seg.RolModulo rm ON rm.IdRol = r.IdRol
    LEFT JOIN seg.Modulo m     ON m.IdModulo = rm.IdModulo
    ORDER BY r.Ambito, r.Nombre, m.Nombre;
END';

  IF OBJECT_ID(N'hab.sp_CambiarTipoHabitacion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_CambiarTipoHabitacion @IdHabitacion INT, @IdTipoHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N''La habitación no existe.'', 1;
    IF NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion AND Activo = 1)
        THROW 50143, N''El tipo de habitación no existe o está inactivo.'', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- que nadie reserve la habitación mientras cambia
        IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = ''ACTIVA''
                     AND r.Estado IN (''PENDIENTE'',''CONFIRMADA'',''CHECKIN'') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50142, N''La habitación tiene reservaciones vigentes: reubíquelas antes de cambiar su tipo.'', 1;
        UPDATE hab.Habitacion SET IdTipoHabitacion = @IdTipoHabitacion WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END';

  IF OBJECT_ID(N'hab.sp_CambiarActivaHabitacion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_CambiarActivaHabitacion @IdHabitacion INT, @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''A'';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N''La habitación no existe.'', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        IF @Activa = 0 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = ''ACTIVA''
                                     AND r.Estado IN (''PENDIENTE'',''CONFIRMADA'',''CHECKIN'') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50145, N''La habitación tiene reservaciones vigentes: reubíquelas antes de desactivarla.'', 1;
        UPDATE hab.Habitacion SET Activa = @Activa WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END';
  IF OBJECT_ID(N'seg.sp_ListarUsuarios',N'P') IS NULL
  BEGIN
   IF OBJECT_ID(N'dbo.Persona',N'U') IS NOT NULL EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarUsuarios @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''V'';
    SELECT u.IdUsuario, u.NombreUsuario, CONCAT(p.Nombre, '' '', p.Apellidos) AS NombreCompleto, p.Correo, u.Activo,
           u.DebeCambiarPassword, u.BloqueadoHasta, u.UltimoAcceso,
           (SELECT STRING_AGG(r.Codigo, '','') WITHIN GROUP (ORDER BY r.Codigo)
            FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE ur.IdUsuario = u.IdUsuario) AS Roles
    FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    ORDER BY u.NombreUsuario;
END';
   ELSE EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarUsuarios @IdUsuarioAdmin INT WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin,''SEGURIDAD'',''V'';
 SELECT u.IdUsuario,u.NombreUsuario,CONCAT(COALESCE(e.Nombre,c.Nombre),N'' '',COALESCE(e.Apellidos,c.Apellidos)) NombreCompleto,
 u.Correo,u.Activo,u.DebeCambiarPassword,u.BloqueadoHasta,u.UltimoAcceso,
 (SELECT STRING_AGG(r.Codigo,'','') WITHIN GROUP(ORDER BY r.Codigo) FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE ur.IdUsuario=u.IdUsuario) Roles
 FROM seg.Usuario u LEFT JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario ORDER BY u.NombreUsuario;
END;';
  END;

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarLogin @Login VARCHAR(150)=NULL,@IdUsuario INT=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 p.Correo,
 p.Nombre,
 p.Apellidos,
 u.PasswordHash,
 u.SecurityStamp,
 u.Activo,
 u.DebeCambiarPassword,
 u.BloqueadoHasta,CAST(IIF(u.BloqueadoHasta>SYSDATETIME(),1,0) AS BIT) Bloqueado,
 CAST(IIF(EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Ambito=''''SISTEMA''''),1,0) AS BIT) AccesoSistema,
 CAST(IIF(EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Ambito=''''APP''''),1,0) AS BIT) AccesoApp

 FROM seg.Usuario u
 JOIN dbo.Persona p ON p.IdPersona=u.IdUsuario
 WHERE (@Id IS NOT NULL
 AND u.IdUsuario=@Id) OR (@Id IS NULL
 AND (u.NombreUsuario=@L OR p.Correo=@L))'',N''@Id INT,@L VARCHAR(150)'',@IdUsuario,@Login;
 ELSE
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 u.Correo,COALESCE(e.Nombre,c.Nombre,'''''''') Nombre,COALESCE(e.Apellidos,c.Apellidos,'''''''') Apellidos,
 u.PasswordHash,
 u.SecurityStamp,
 u.Activo,
 u.DebeCambiarPassword,
 u.BloqueadoHasta,CAST(IIF(u.BloqueadoHasta>SYSDATETIME(),1,0) AS BIT) Bloqueado,
 CAST(IIF(u.TipoUsuario=''''EMPLEADO''''
 AND EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Codigo<>''''CLIENTE''''),1,0) AS BIT) AccesoSistema,
 CAST(IIF(u.TipoUsuario=''''CLIENTE'''',1,0) AS BIT) AccesoApp

 FROM seg.Usuario u LEFT
 JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT
 JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario
 WHERE (@Id IS NOT NULL
 AND u.IdUsuario=@Id) OR (@Id IS NULL
 AND (u.NombreUsuario=@L OR u.Correo=@L))'',N''@Id INT,@L VARCHAR(150)'',@IdUsuario,@Login;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RolesSesion @IdUsuario INT WITH EXECUTE AS OWNER AS
BEGIN SET NOCOUNT ON; SELECT r.Codigo,r.Nombre,r.NivelAutoridad
 FROM seg.Rol r
 JOIN seg.UsuarioRol ur ON ur.IdRol=r.IdRol
 WHERE ur.IdUsuario=@IdUsuario
 AND r.Activo=1 ORDER BY r.NivelAutoridad DESC,r.Codigo; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarPerfil @IdUsuario INT WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 p.Nombre,
 p.Apellidos,
 p.Correo,
 p.Telefono,
 u.Activo,
 u.DebeCambiarPassword,f.RutaArchivo
 FROM seg.Usuario u
 JOIN dbo.Persona p ON p.IdPersona=u.IdUsuario LEFT
 JOIN seg.UsuarioFoto f ON f.IdUsuario=u.IdUsuario
 WHERE u.IdUsuario=@Id'',N''@Id INT'',@IdUsuario;
 ELSE
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,COALESCE(e.Nombre,c.Nombre,'''''''') Nombre,COALESCE(e.Apellidos,c.Apellidos,'''''''') Apellidos,
 u.Correo,COALESCE(e.Telefono,c.Telefono) Telefono,
 u.Activo,
 u.DebeCambiarPassword,f.RutaArchivo
 FROM seg.Usuario u LEFT
 JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT
 JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario LEFT
 JOIN seg.UsuarioFoto f ON f.IdUsuario=u.IdUsuario
 WHERE u.IdUsuario=@Id'',N''@Id INT'',@IdUsuario;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_EditarPerfil @IdUsuario INT,@Nombre NVARCHAR(60),@Apellidos NVARCHAR(100),@Correo VARCHAR(150),@Telefono VARCHAR(20)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRY
  BEGIN TRAN;
  IF NOT EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE IdUsuario=@IdUsuario
 AND Activo=1) THROW 50110,N''Cuenta no disponible.'',1;
  IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
   EXEC sys.sp_executesql N''UPDATE dbo.Persona SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdPersona=@Id'',N''@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@Id INT'',@Nombre,@Apellidos,@Correo,@Telefono,@IdUsuario;
  ELSE
  BEGIN
   EXEC sys.sp_executesql N''UPDATE seg.Usuario SET Correo=@C
 WHERE IdUsuario=@Id; UPDATE rh.Empleado SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdUsuario=@Id; UPDATE res.Cliente SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdUsuario=@Id'',N''@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@Id INT'',@Nombre,@Apellidos,@Correo,@Telefono,@IdUsuario;
  END;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarNombreUsuario @IdUsuario INT,@NombreUsuario VARCHAR(50) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF LEN(@NombreUsuario)<4 OR @NombreUsuario LIKE ''%[^A-Za-z0-9._-]%'' COLLATE Latin1_General_100_BIN2 THROW 50931,N''Nombre de usuario inválido.'',1;
 BEGIN TRY
  BEGIN TRAN;
  IF EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE NombreUsuario=@NombreUsuario
 AND IdUsuario<>@IdUsuario) THROW 50932,N''El nombre de usuario ya está registrado.'',1;
  UPDATE seg.Usuario SET NombreUsuario=@NombreUsuario
 WHERE IdUsuario=@IdUsuario
 AND Activo=1;
  IF @@ROWCOUNT<>1 THROW 50110,N''Cuenta no disponible.'',1;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarFotoPerfil @IdUsuario INT,@RutaArchivo VARCHAR(100) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @RutaArchivo LIKE ''%/%'' OR @RutaArchivo LIKE ''%\%'' OR @RutaArchivo LIKE ''%:%'' THROW 50933,N''Referencia de fotografía inválida.'',1;
 BEGIN TRY
  BEGIN TRAN;
  IF NOT EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE IdUsuario=@IdUsuario
 AND Activo=1) THROW 50110,N''Cuenta no disponible.'',1;
  UPDATE seg.UsuarioFoto SET RutaArchivo=@RutaArchivo,FechaRegistro=SYSUTCDATETIME()
 WHERE IdUsuario=@IdUsuario;
  IF @@ROWCOUNT=0 INSERT seg.UsuarioFoto(IdUsuario,RutaArchivo) VALUES(@IdUsuario,@RutaArchivo);
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_EstadoAprovisionamiento AS
BEGIN
 SET NOCOUNT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1 THROW 50100,N''El aprovisionamiento exige una identidad de instalación autorizada.'',1;
 SELECT CAST(IIF(EXISTS(SELECT 1
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'') OR EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE r.Codigo=''JEFE''),1,0) AS BIT) Inicializado;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_AprovisionarJefe
 @NombreUsuario VARCHAR(50),@PasswordHash VARCHAR(255),@Nombre NVARCHAR(60),@Apellidos NVARCHAR(100),@Correo VARCHAR(150),
 @TipoIdentificacion VARCHAR(15),@Identificacion VARCHAR(30),@Telefono VARCHAR(20)=NULL,
 @IdPuesto INT,@TipoSalario VARCHAR(10),@MontoSalario DECIMAL(12,2),@FechaIngreso DATE
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1 THROW 50100,N''El aprovisionamiento exige una identidad de instalación autorizada.'',1;
 BEGIN TRY
  BEGIN TRAN;
  DECLARE @r INT,@Id INT;
  EXEC @r=sys.sp_getapplock @Resource=N''HotelDB.JefeInicial'',@LockMode=''Exclusive'',@LockOwner=''Transaction'',@LockTimeout=10000;
  IF @r<0 THROW 50082,N''Hay otro aprovisionamiento en curso.'',1;
  IF EXISTS(SELECT 1
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'')
  BEGIN
   SELECT IdUsuario,CAST(0 AS BIT) Creado
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'';
   COMMIT; RETURN;
  END;
  SELECT TOP(1) @Id=ur.IdUsuario
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE r.Codigo=''JEFE'' ORDER BY ur.IdUsuario;
  IF @Id IS NOT NULL
  BEGIN
   INSERT seg.Aprovisionamiento(Clave,IdUsuario) VALUES(''JEFE_INICIAL'',@Id);
   SELECT @Id IdUsuario,CAST(0 AS BIT) Creado; COMMIT; RETURN;
  END;
  IF EXISTS(SELECT 1
 FROM seg.Usuario
 WHERE NombreUsuario=@NombreUsuario) THROW 50934,N''El usuario solicitado ya pertenece a otra cuenta. No se modificó.'',1;
  IF NOT EXISTS(SELECT 1
 FROM rh.Puesto
 WHERE IdPuesto=@IdPuesto
 AND Activo=1) THROW 50935,N''Indique un puesto activo existente.'',1;
  IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
   EXEC sys.sp_executesql N''IF EXISTS(SELECT 1
 FROM dbo.Persona
 WHERE Correo=@C OR (TipoIdentificacion=@TI
 AND Identificacion=@I)) THROW 50936,N''''La persona ya existe. Revise el vínculo antes de aprovisionar.'''',1;
    INSERT dbo.Persona(TipoIdentificacion,Identificacion,Nombre,Apellidos,Correo,Telefono) VALUES(@TI,@I,@N,@A,@C,@T);
    SET @Id=CONVERT(INT,SCOPE_IDENTITY());
    INSERT rh.Empleado(IdEmpleado,IdPuesto,TipoSalario,MontoSalario,FechaIngreso) VALUES(@Id,@P,@TS,@M,@F);
    INSERT seg.Usuario(IdUsuario,NombreUsuario,PasswordHash,DebeCambiarPassword) VALUES(@Id,@U,@H,1);'',
    N''@TI VARCHAR(15),@I VARCHAR(30),@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@P INT,@TS VARCHAR(10),@M DECIMAL(12,2),@F DATE,@U VARCHAR(50),@H VARCHAR(255),@Id INT OUTPUT'',
    @TipoIdentificacion,@Identificacion,@Nombre,@Apellidos,@Correo,@Telefono,@IdPuesto,@TipoSalario,@MontoSalario,@FechaIngreso,@NombreUsuario,@PasswordHash,@Id OUTPUT;
  ELSE
   EXEC sys.sp_executesql N''IF EXISTS(SELECT 1
 FROM rh.Empleado
 WHERE Identificacion=@I OR Correo=@C) THROW 50936,N''''El empleado ya existe. Revise el vínculo antes de aprovisionar.'''',1;
    INSERT seg.Usuario(NombreUsuario,Correo,PasswordHash,TipoUsuario,DebeCambiarPassword) VALUES(@U,@C,@H,''''EMPLEADO'''',1);
    SET @Id=CONVERT(INT,SCOPE_IDENTITY());
    INSERT rh.Empleado(IdUsuario,Identificacion,Nombre,Apellidos,Correo,Telefono,IdPuesto,TipoSalario,MontoSalario,FechaIngreso) VALUES(@Id,@I,@N,@A,@C,@T,@P,@TS,@M,@F);'',
    N''@I VARCHAR(30),@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@P INT,@TS VARCHAR(10),@M DECIMAL(12,2),@F DATE,@U VARCHAR(50),@H VARCHAR(255),@Id INT OUTPUT'',
    @Identificacion,@Nombre,@Apellidos,@Correo,@Telefono,@IdPuesto,@TipoSalario,@MontoSalario,@FechaIngreso,@NombreUsuario,@PasswordHash,@Id OUTPUT;
  INSERT seg.UsuarioRol(IdUsuario,IdRol) SELECT @Id,IdRol
 FROM seg.Rol
 WHERE Codigo=''JEFE'';
  INSERT seg.Aprovisionamiento(Clave,IdUsuario) VALUES(''JEFE_INICIAL'',@Id);
  COMMIT;
  SELECT @Id IdUsuario,CAST(1 AS BIT) Creado;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER seg.trg_Aprovisionamiento_Inmutable ON seg.Aprovisionamiento INSTEAD OF UPDATE,DELETE AS
BEGIN THROW 50937,N''El registro de aprovisionamiento es permanente y no se reinicia.'',1; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER seg.trg_UsuarioRol_Jerarquia ON seg.UsuarioRol AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @Actor INT=TRY_CAST(SESSION_CONTEXT(N''IdUsuario'') AS INT);
 IF EXISTS(SELECT 1
 FROM inserted i
 JOIN seg.Rol r ON r.IdRol=i.IdRol
 WHERE r.Codigo=''JEFE'')
    OR EXISTS(SELECT 1
 FROM deleted d
 JOIN seg.Rol r ON r.IdRol=d.IdRol
 WHERE r.Codigo=''JEFE'')
 BEGIN
  IF @Actor IS NOT NULL
 AND NOT EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=@Actor
 AND r.Codigo=''JEFE'')
   THROW 50100,N''Solo el Jefe General puede administrar el rol JEFE.'',1;
  IF @Actor IS NULL
 AND ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1
   THROW 50100,N''No existe un actor autorizado para administrar el rol JEFE.'',1;
 END;
 IF EXISTS(SELECT 1
 FROM deleted d
 JOIN seg.Rol r ON r.IdRol=d.IdRol
 WHERE r.Codigo=''JEFE'')
   
 AND NOT EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 JOIN seg.Usuario u ON u.IdUsuario=ur.IdUsuario
 WHERE r.Codigo=''JEFE''
 AND u.Activo=1)
   THROW 50938,N''No se puede quitar el último Jefe General activo.'',1;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarPasswordVerificado @IdUsuario INT,@PasswordHash VARCHAR(255),@HashEsperado VARCHAR(255) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRY
  BEGIN TRANSACTION;
  IF NOT EXISTS(SELECT 1 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK) WHERE IdUsuario=@IdUsuario AND Activo=1 AND PasswordHash=@HashEsperado)
   THROW 50082,N''La cuenta cambió durante la operación. Inicie sesión nuevamente.'',1;
  EXEC seg.sp_CambiarPassword @IdUsuario=@IdUsuario,@PasswordHash=@PasswordHash;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RequisitosAprovisionamiento AS
BEGIN
 SET NOCOUNT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1
  THROW 50100,N''Se requiere una identidad de instalación autorizada.'',1;
 SELECT CAST(IIF(OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL,1,0) AS BIT) RequiereTipoIdentificacion;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_TocarVersionHabitacion @IdHabitacion INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''E'';
 UPDATE hab.Habitacion SET Estado=Estado WHERE IdHabitacion=@IdHabitacion;
 IF @@ROWCOUNT<>1 THROW 50144,N''La habitación no existe.'',1;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_RegistrarHabitacion
 @IdHabitacion INT OUTPUT,@IdEdificio INT,@IdPiso INT,@NumeroEnPiso TINYINT,
 @IdTipoHabitacion INT,@Estado VARCHAR(15),@Amenidades NVARCHAR(MAX),@IdUsuario INT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''C'';
 IF @Estado IS NULL OR @Estado NOT IN(''DISPONIBLE'',''LIMPIEZA'',''MANTENIMIENTO'',''FUERA_SERVICIO'') THROW 50915,N''Estado inicial inválido.'',1;
 IF ISJSON(@Amenidades)<>1 OR LEFT(LTRIM(@Amenidades),1)<>''['' THROW 50911,N''Amenidades inválidas.'',1;
 IF EXISTS(SELECT 1 FROM OPENJSON(@Amenidades) WHERE type<>2 OR TRY_CONVERT(INT,value) IS NULL) OR (SELECT COUNT(*) FROM OPENJSON(@Amenidades))>100
  THROW 50911,N''Amenidades inválidas.'',1;
 BEGIN TRY
  SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
  BEGIN TRAN;
  EXEC res.sp_BloquearDisponibilidad;
  DECLARE @Codigo CHAR(1),@NumeroPiso TINYINT;
  SELECT @Codigo=e.Codigo,@NumeroPiso=p.Numero FROM hab.Piso p JOIN hab.Edificio e ON e.IdEdificio=p.IdEdificio
  WHERE p.IdPiso=@IdPiso AND e.IdEdificio=@IdEdificio AND e.Numero BETWEEN 1 AND 4 AND p.Numero BETWEEN 1 AND 6;
  IF @Codigo IS NULL OR @NumeroEnPiso NOT BETWEEN 1 AND 10 THROW 50915,N''Ubicación física inválida.'',1;
  IF (SELECT COUNT(*) FROM hab.Habitacion WITH(UPDLOCK,HOLDLOCK))>=240 THROW 50916,N''El inventario está completo.'',1;
  IF EXISTS(SELECT 1 FROM hab.Habitacion WHERE IdPiso=@IdPiso AND NumeroEnPiso=@NumeroEnPiso) THROW 50917,N''La ubicación ya está registrada.'',1;
  IF NOT EXISTS(SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion=@IdTipoHabitacion AND Activo=1) THROW 50143,N''Tipo no disponible.'',1;
  IF EXISTS(SELECT 1 FROM OPENJSON(@Amenidades) j WHERE NOT EXISTS(SELECT 1 FROM hab.Amenidad a WHERE a.IdAmenidad=CONVERT(INT,j.value) AND a.Activa=1))
   THROW 50913,N''Una amenidad no existe o está inactiva.'',1;
  INSERT hab.Habitacion(IdPiso,NumeroEnPiso,Codigo,IdTipoHabitacion,Estado,Activa)
  VALUES(@IdPiso,@NumeroEnPiso,CONCAT(@Codigo,''-'',@NumeroPiso,RIGHT(CONCAT(''0'',@NumeroEnPiso),2)),@IdTipoHabitacion,@Estado,1);
  SET @IdHabitacion=CONVERT(INT,SCOPE_IDENTITY());
  INSERT hab.HabitacionAmenidad(IdHabitacion,IdAmenidad) SELECT @IdHabitacion,CONVERT(INT,value) FROM OPENJSON(@Amenidades) GROUP BY CONVERT(INT,value);
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  IF OBJECT_ID('hab.sp_AdministrarFotoHabitacion','P') IS NULL EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_AdministrarFotoHabitacion
    @IdHabitacion INT,
    @RowVersion BINARY(8),
    @Operacion VARCHAR(10),
    @IdUsuario INT,
    @IdFoto INT = NULL,
    @RutaArchivo VARCHAR(100) = NULL,
    @EsPrincipal BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF @Operacion NOT IN (''AGREGAR'',''ELIMINAR'',''PRINCIPAL'') OR @Operacion IS NULL
        THROW 50920, N''Operación de fotografía inválida.'', 1;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC res.sp_BloquearDisponibilidad;
        DECLARE @Actual BINARY(8);
        SELECT @Actual = RowVer FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Actual IS NULL THROW 50030, N''La habitación no existe.'', 1;
        IF @RowVersion IS NULL OR @Actual <> @RowVersion
            THROW 50082, N''Otro usuario modificó la habitación. Vuelva a consultarla antes de guardar.'', 1;
        IF @Operacion = ''AGREGAR''
        BEGIN
            IF @RutaArchivo IS NULL OR @RutaArchivo LIKE ''%/%'' OR @RutaArchivo LIKE ''%\%'' OR @RutaArchivo LIKE ''%:%''
                THROW 50921, N''Referencia de fotografía inválida.'', 1;
            DECLARE @Cantidad INT = (SELECT COUNT(*) FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion);
            IF @Cantidad >= 12 THROW 50922, N''Se permiten hasta 12 fotografías por habitación.'', 1;
            IF @Cantidad = 0 SET @EsPrincipal = 1;
            IF @EsPrincipal = 1 UPDATE hab.HabitacionFoto SET EsPrincipal = 0 WHERE IdHabitacion = @IdHabitacion;
            DECLARE @Orden INT = ISNULL((SELECT MAX(OrdenVisualizacion) + 1 FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion), 0);
            INSERT hab.HabitacionFoto(IdHabitacion, RutaArchivo, EsPrincipal, OrdenVisualizacion)
            VALUES (@IdHabitacion, @RutaArchivo, @EsPrincipal, @Orden);
        END
        ELSE
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.HabitacionFoto WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion)
                THROW 50030, N''La fotografía no pertenece a esta habitación.'', 1;
            IF @Operacion = ''PRINCIPAL''
            BEGIN
                UPDATE hab.HabitacionFoto SET EsPrincipal = 0 WHERE IdHabitacion = @IdHabitacion;
                UPDATE hab.HabitacionFoto SET EsPrincipal = 1 WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion;
            END
            ELSE
            BEGIN
                DELETE hab.HabitacionFoto WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion;
                IF NOT EXISTS (SELECT 1 FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion AND EsPrincipal = 1)
                BEGIN
                    DECLARE @Siguiente INT = (SELECT TOP (1) IdFoto FROM hab.HabitacionFoto
                        WHERE IdHabitacion = @IdHabitacion ORDER BY OrdenVisualizacion, IdFoto);
                    UPDATE hab.HabitacionFoto SET EsPrincipal = 1 WHERE IdFoto = @Siguiente;
                END;
            END;
        END;
        -- Una modificación de la galería también invalida versiones anteriores de la habitación.
        UPDATE hab.Habitacion SET Activa = Activa WHERE IdHabitacion = @IdHabitacion;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;';
  IF OBJECT_ID('hab.vw_AmenidadesHabitacion','V') IS NULL EXEC sys.sp_executesql N'CREATE VIEW hab.vw_AmenidadesHabitacion
AS
SELECT h.IdHabitacion, h.Codigo AS Habitacion, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(0 AS BIT) AS EsExtra
FROM hab.Habitacion h
JOIN hab.TipoHabitacionAmenidad ta ON ta.IdTipoHabitacion = h.IdTipoHabitacion
JOIN hab.Amenidad a ON a.IdAmenidad = ta.IdAmenidad AND a.Activa = 1
UNION ALL
SELECT h.IdHabitacion, h.Codigo, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(1 AS BIT)
FROM hab.HabitacionAmenidad ha
JOIN hab.Habitacion h ON h.IdHabitacion = ha.IdHabitacion
JOIN hab.Amenidad a   ON a.IdAmenidad = ha.IdAmenidad AND a.Activa = 1
WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad ta
                  WHERE ta.IdTipoHabitacion = h.IdTipoHabitacion AND ta.IdAmenidad = ha.IdAmenidad);';
  IF OBJECT_ID('hab.sp_ConfigurarAmenidad','P') IS NULL
     OR CHARINDEX(N'Este procedimiento requiere una habitación.',OBJECT_DEFINITION(OBJECT_ID('hab.sp_ConfigurarAmenidad')))>0
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_ConfigurarAmenidad @IdAmenidad INT, @Asignar BIT, @IdTipoHabitacion INT = NULL, @IdHabitacion INT = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF (@IdTipoHabitacion IS NULL AND @IdHabitacion IS NULL) OR (@IdTipoHabitacion IS NOT NULL AND @IdHabitacion IS NOT NULL)
        THROW 50141, N''Indique el tipo de habitación o la habitación (solo uno de los dos).'', 1;
    IF @IdTipoHabitacion IS NOT NULL
    BEGIN
        IF @Asignar = 1
            INSERT hab.TipoHabitacionAmenidad(IdTipoHabitacion, IdAmenidad)
            SELECT @IdTipoHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad;
    END
    ELSE
    BEGIN
        IF @Asignar = 1
            INSERT hab.HabitacionAmenidad(IdHabitacion, IdAmenidad)
            SELECT @IdHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad;
    END
END';
  -- Solo se adaptan las firmas antiguas; si las firmas del compañero ya están instaladas no se tocan.
  IF OBJECT_ID('dbo.Persona','U') IS NULL
   EXEC(N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerUsuarioLogin @Login VARCHAR(150) WITH EXECUTE AS OWNER AS BEGIN SET NOCOUNT ON; EXEC seg.sp_ConsultarLogin @Login=@Login; END');
  IF EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_GuardarRefreshToken') AND name='@Expira')
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarRefreshToken @IdUsuario INT, @TokenHash BINARY(32),
                                            @Ip VARCHAR(45) = NULL, @Dispositivo VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT), SYSDATETIME());
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHash, @Expira, @Ip, @Dispositivo);
    SELECT @Expira AS FechaExpiracion;
END';
  IF EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_RotarRefreshToken') AND name='@Expira')
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RotarRefreshToken @TokenHashActual BINARY(32), @TokenHashNuevo BINARY(32), @Ip VARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Id BIGINT, @IdUsuario INT, @Revocado DATETIME2(0), @Exp DATETIME2(0), @Disp VARCHAR(100),
            @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT), SYSDATETIME());
    BEGIN TRAN;
    SELECT @Id = IdRefreshToken, @IdUsuario = IdUsuario, @Revocado = FechaRevocacion, @Exp = FechaExpiracion, @Disp = Dispositivo
    FROM seg.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE TokenHash = @TokenHashActual;
    IF @Id IS NULL BEGIN ROLLBACK; THROW 50110, N''Token inválido.'', 1; END
    IF @Revocado IS NOT NULL
    BEGIN
        UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaRevocacion IS NULL;
        UPDATE seg.Usuario SET SecurityStamp = NEWID() WHERE IdUsuario = @IdUsuario;
        COMMIT;
        THROW 50111, N''Token reutilizado: por seguridad se cerraron todas las sesiones del usuario.'', 1;
    END
    IF @Exp <= SYSDATETIME() OR NOT EXISTS (SELECT 1 FROM seg.Usuario WHERE IdUsuario = @IdUsuario AND Activo = 1)
    BEGIN ROLLBACK; THROW 50112, N''Sesión expirada.'', 1; END
    UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME(), ReemplazadoPor = @TokenHashNuevo WHERE IdRefreshToken = @Id;
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHashNuevo, @Expira, @Ip, @Disp);
    COMMIT;
    SELECT IdUsuario, SecurityStamp, @Expira AS FechaExpiracion FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END';
  IF NOT EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_RegistrarIntentoLogin') AND name='@Origen')
  BEGIN
   DECLARE @def NVARCHAR(MAX)=OBJECT_DEFINITION(OBJECT_ID('seg.sp_RegistrarIntentoLogin'));
   IF CHARINDEX(N'@Dispositivo NVARCHAR(100) = NULL',@def)=0 THROW 50992,N'Firma de login antigua no reconocida; revisar antes de alterar.',1;
   SET @def=REPLACE(@def,N'CREATE PROCEDURE',N'CREATE OR ALTER PROCEDURE');
   SET @def=REPLACE(@def,N'@Dispositivo NVARCHAR(100) = NULL',N'@Dispositivo NVARCHAR(100) = NULL, @Origen VARCHAR(3) = NULL');
   EXEC sys.sp_executesql @def;
  END;
  IF NOT EXISTS(SELECT 1 FROM dbo.Parametro WHERE Clave='DIAS_VIGENCIA_REFRESH_TOKEN')
   INSERT dbo.Parametro(Clave,Valor,Descripcion) VALUES('DIAS_VIGENCIA_REFRESH_TOKEN',7,N'Vigencia de refresh del script aprobado');
  DENY EXECUTE ON seg.sp_AprovisionarJefe TO rol_api;
  DENY EXECUTE ON seg.sp_EstadoAprovisionamiento TO rol_api;
  DENY EXECUTE ON seg.sp_RequisitosAprovisionamiento TO rol_api;
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(8,N'Integración con backend actualizado, perfil y gestión de habitaciones');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
