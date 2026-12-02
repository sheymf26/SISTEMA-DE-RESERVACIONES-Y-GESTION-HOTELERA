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
 WHERE Version=6) THROW 50903,N'Aplique primero la actualización 006.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=7)
 BEGIN
  IF NOT EXISTS(SELECT 1
 FROM dbo.Parametro
 WHERE Clave='DIAS_VIGENCIA_REFRESH_TOKEN')
   INSERT dbo.Parametro(Clave,Valor,Descripcion) VALUES('DIAS_VIGENCIA_REFRESH_TOKEN',7,N'Días de vigencia de una sesión; política del script aprobado');
  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarRefreshCompatible @IdUsuario INT,@TokenHash BINARY(32),@Ip VARCHAR(45)=NULL,@Dispositivo VARCHAR(100)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1
 FROM sys.parameters
 WHERE object_id=OBJECT_ID(''seg.sp_GuardarRefreshToken'')
 AND name=''@Expira'')
 BEGIN
  DECLARE @Expira DATETIME2(0)=DATEADD(DAY,CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT),SYSDATETIME());
  EXEC seg.sp_GuardarRefreshToken @IdUsuario=@IdUsuario,@TokenHash=@TokenHash,@Expira=@Expira,@Ip=@Ip,@Dispositivo=@Dispositivo;
  SELECT @Expira FechaExpiracion;
 END
 ELSE EXEC sys.sp_executesql N''EXEC seg.sp_GuardarRefreshToken @IdUsuario=@U,@TokenHash=@H,@Ip=@I,@Dispositivo=@D'',N''@U INT,@H BINARY(32),@I VARCHAR(45),@D VARCHAR(100)'',@IdUsuario,@TokenHash,@Ip,@Dispositivo;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RotarRefreshCompatible @TokenHashActual BINARY(32),@TokenHashNuevo BINARY(32),@Ip VARCHAR(45)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1
 FROM sys.parameters
 WHERE object_id=OBJECT_ID(''seg.sp_RotarRefreshToken'')
 AND name=''@Expira'')
 BEGIN
  DECLARE @Expira DATETIME2(0)=DATEADD(DAY,CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT),SYSDATETIME());
  EXEC seg.sp_RotarRefreshToken @TokenHashActual=@TokenHashActual,@TokenHashNuevo=@TokenHashNuevo,@Expira=@Expira,@Ip=@Ip;
 END
 ELSE EXEC sys.sp_executesql N''EXEC seg.sp_RotarRefreshToken @TokenHashActual=@A,@TokenHashNuevo=@N,@Ip=@I'',N''@A BINARY(32),@N BINARY(32),@I VARCHAR(45)'',@TokenHashActual,@TokenHashNuevo,@Ip;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ExpiracionRefresh @TokenHash BINARY(32) WITH EXECUTE AS OWNER AS
BEGIN SET NOCOUNT ON; SELECT FechaExpiracion
 FROM seg.RefreshToken
 WHERE TokenHash=@TokenHash
 AND FechaRevocacion IS NULL; END;';
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(7,N'Compatibilidad de renovación de sesión entre versiones');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
