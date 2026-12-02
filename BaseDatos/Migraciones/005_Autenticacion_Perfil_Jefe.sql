-- Cambios acotados a autenticación y perfil. Admite Persona compartida y la versión anterior con datos en Empleado.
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
 BEGIN TRANSACTION;
 DECLARE @r INT;
 EXEC @r=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
 IF @r<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=4) THROW 50903,N'Aplique las actualizaciones anteriores.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=5)
 BEGIN
  IF COL_LENGTH('seg.Rol','NivelAutoridad') IS NULL EXEC(N'ALTER TABLE seg.Rol ADD NivelAutoridad INT NOT NULL CONSTRAINT DF_Rol_NivelAutoridad DEFAULT 0');
  EXEC(N'UPDATE seg.Rol SET NivelAutoridad=50
 WHERE Codigo=''ADMIN'';
   IF NOT EXISTS(SELECT 1
 FROM seg.Rol
 WHERE Codigo=''JEFE'')
   BEGIN
    IF COL_LENGTH(''seg.Rol'',''Ambito'') IS NOT NULL EXEC(N''INSERT seg.Rol(Codigo,Nombre,Ambito,NivelAutoridad) VALUES(''''JEFE'''',N''''Jefe General'''',''''SISTEMA'''',100)'');
    ELSE INSERT seg.Rol(Codigo,Nombre,NivelAutoridad) VALUES(''JEFE'',N''Jefe General'',100);
   END;');
  INSERT seg.RolModulo(IdRol,IdModulo,PuedeVer,PuedeCrear,PuedeEditar,PuedeAnular)
  SELECT r.IdRol,m.IdModulo,1,1,1,1
 FROM seg.Rol r CROSS
 JOIN seg.Modulo m
 WHERE r.Codigo='JEFE'
 AND NOT EXISTS(SELECT 1
 FROM seg.RolModulo x
 WHERE x.IdRol=r.IdRol
 AND x.IdModulo=m.IdModulo);
  IF OBJECT_ID('seg.UsuarioFoto','U') IS NULL
   CREATE TABLE seg.UsuarioFoto(IdUsuario INT NOT NULL PRIMARY KEY REFERENCES seg.Usuario(IdUsuario),
    RutaArchivo VARCHAR(100) NOT NULL UNIQUE,
    FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  IF OBJECT_ID('seg.Aprovisionamiento','U') IS NULL
   CREATE TABLE seg.Aprovisionamiento(Clave VARCHAR(50) NOT NULL PRIMARY KEY,
    IdUsuario INT NOT NULL REFERENCES seg.Usuario(IdUsuario),
    FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  INSERT seg.Aprovisionamiento(Clave,IdUsuario)
  SELECT TOP(1) 'JEFE_INICIAL',ur.IdUsuario
 FROM seg.UsuarioRol ur
 
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE r.Codigo='JEFE'
 
 AND NOT EXISTS(SELECT 1
 FROM seg.Aprovisionamiento
 WHERE Clave='JEFE_INICIAL') ORDER BY ur.IdUsuario;

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarLogin @Login VARCHAR(150)=NULL,@IdUsuario INT=NULL AS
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarEstadoSesion @IdUsuario INT AS
BEGIN SET NOCOUNT ON; SELECT SecurityStamp,Activo,DebeCambiarPassword
 FROM seg.Usuario
 WHERE IdUsuario=@IdUsuario; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_IntentoLoginCompatible @Login VARCHAR(150),@Exitoso BIT,@Origen VARCHAR(3),@Ip VARCHAR(45)=NULL,@Dispositivo NVARCHAR(100)=NULL AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1
 FROM sys.parameters
 WHERE object_id=OBJECT_ID(''seg.sp_RegistrarIntentoLogin'')
 AND name=''@Origen'')
  EXEC sys.sp_executesql N''EXEC seg.sp_RegistrarIntentoLogin @Login,@Exitoso,@Origen,@Ip,@Dispositivo'',N''@Login VARCHAR(150),@Exitoso BIT,@Origen VARCHAR(3),@Ip VARCHAR(45),@Dispositivo NVARCHAR(100)'',@Login,@Exitoso,@Origen,@Ip,@Dispositivo;
 ELSE EXEC seg.sp_RegistrarIntentoLogin @Login=@Login,@Exitoso=@Exitoso,@Ip=@Ip,@Dispositivo=@Dispositivo;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RolesSesion @IdUsuario INT AS
BEGIN SET NOCOUNT ON; SELECT r.Codigo,r.Nombre,r.NivelAutoridad
 FROM seg.Rol r
 JOIN seg.UsuarioRol ur ON ur.IdRol=r.IdRol
 WHERE ur.IdUsuario=@IdUsuario
 AND r.Activo=1 ORDER BY r.NivelAutoridad DESC,r.Codigo; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarPerfil @IdUsuario INT AS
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_EditarPerfil @IdUsuario INT,@Nombre NVARCHAR(60),@Apellidos NVARCHAR(100),@Correo VARCHAR(150),@Telefono VARCHAR(20)=NULL AS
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarNombreUsuario @IdUsuario INT,@NombreUsuario VARCHAR(50) AS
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarFotoPerfil @IdUsuario INT,@RutaArchivo VARCHAR(100) AS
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ActualizarPassword @IdUsuario INT,@PasswordHash VARCHAR(255),@DebeCambiar BIT,@HashEsperado VARCHAR(255)=NULL AS
BEGIN
 SET NOCOUNT ON;
 UPDATE seg.Usuario SET PasswordHash=@PasswordHash,DebeCambiarPassword=@DebeCambiar

 WHERE IdUsuario=@IdUsuario
 AND Activo=1
 AND (@HashEsperado IS NULL OR PasswordHash=@HashEsperado);
 IF @@ROWCOUNT<>1 THROW 50082,N''La cuenta cambió durante la operación. Inicie sesión nuevamente.'',1;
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
  -- El rol de ejecución de la API no puede aprovisionar una cuenta privilegiada.
  DENY EXECUTE ON seg.sp_AprovisionarJefe TO rol_api;
  DENY EXECUTE ON seg.sp_EstadoAprovisionamiento TO rol_api;
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(5,N'Autenticación real, perfil y aprovisionamiento de Jefe General');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
