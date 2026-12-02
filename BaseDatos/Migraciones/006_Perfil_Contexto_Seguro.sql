-- Los SQL dinámicos parametrizados necesitan contexto propietario para respetar el DENY original de seg.
-- No se amplían los permisos de rol_api. El aprovisionamiento conserva su control de instalador.
USE HotelDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRANSACTION;
 DECLARE @r INT;
 EXEC @r=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
 IF @r<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=5) THROW 50903,N'Aplique primero la actualización 005.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=6)
 BEGIN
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarEstadoSesion @IdUsuario INT WITH EXECUTE AS OWNER AS
BEGIN SET NOCOUNT ON; SELECT SecurityStamp,Activo,DebeCambiarPassword
 FROM seg.Usuario
 WHERE IdUsuario=@IdUsuario; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_IntentoLoginCompatible @Login VARCHAR(150),@Exitoso BIT,@Origen VARCHAR(3),@Ip VARCHAR(45)=NULL,@Dispositivo NVARCHAR(100)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1
 FROM sys.parameters
 WHERE object_id=OBJECT_ID(''seg.sp_RegistrarIntentoLogin'')
 AND name=''@Origen'')
  EXEC sys.sp_executesql N''EXEC seg.sp_RegistrarIntentoLogin @Login,@Exitoso,@Origen,@Ip,@Dispositivo'',N''@Login VARCHAR(150),@Exitoso BIT,@Origen VARCHAR(3),@Ip VARCHAR(45),@Dispositivo NVARCHAR(100)'',@Login,@Exitoso,@Origen,@Ip,@Dispositivo;
 ELSE EXEC seg.sp_RegistrarIntentoLogin @Login=@Login,@Exitoso=@Exitoso,@Ip=@Ip,@Dispositivo=@Dispositivo;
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

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ActualizarPassword @IdUsuario INT,@PasswordHash VARCHAR(255),@DebeCambiar BIT,@HashEsperado VARCHAR(255)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 UPDATE seg.Usuario SET PasswordHash=@PasswordHash,DebeCambiarPassword=@DebeCambiar

 WHERE IdUsuario=@IdUsuario
 AND Activo=1
 AND (@HashEsperado IS NULL OR PasswordHash=@HashEsperado);
 IF @@ROWCOUNT<>1 THROW 50082,N''La cuenta cambió durante la operación. Inicie sesión nuevamente.'',1;
END;';
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(6,N'Ejecución de perfil compatible con permisos mínimos');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
