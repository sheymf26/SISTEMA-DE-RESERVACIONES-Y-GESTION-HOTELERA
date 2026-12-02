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
 WHERE Version=3) THROW 50903,N'Aplique primero 001, 002 y 003.',1;
 IF NOT EXISTS(SELECT 1
 FROM dbo.VersionEsquema
 WHERE Version=4)
 BEGIN
  -- Campos desconocidos quedan NULL: no se inventan cantidades ni tipos de camas.
  IF COL_LENGTH('hab.TipoHabitacion','CantidadCamas') IS NULL ALTER TABLE hab.TipoHabitacion ADD CantidadCamas TINYINT NULL;
  IF COL_LENGTH('hab.TipoHabitacion','TipoCama') IS NULL ALTER TABLE hab.TipoHabitacion ADD TipoCama VARCHAR(12) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','MetrosCuadrados') IS NULL ALTER TABLE hab.TipoHabitacion ADD MetrosCuadrados DECIMAL(6,2) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','CodigoCabys') IS NULL ALTER TABLE hab.TipoHabitacion ADD CodigoCabys CHAR(13) NULL;
  IF OBJECT_ID('hab.Amenidad','U') IS NULL
   CREATE TABLE hab.Amenidad(IdAmenidad INT IDENTITY PRIMARY KEY,
    Codigo VARCHAR(30) NOT NULL UNIQUE,
    Nombre NVARCHAR(60) NOT NULL,
    Descripcion NVARCHAR(200) NULL,
    Activa BIT NOT NULL DEFAULT 1);
  IF OBJECT_ID('hab.TipoHabitacionAmenidad','U') IS NULL
   CREATE TABLE hab.TipoHabitacionAmenidad(IdTipoHabitacionAmenidad INT IDENTITY PRIMARY KEY,
    IdTipoHabitacion INT NOT NULL REFERENCES hab.TipoHabitacion(IdTipoHabitacion),
    IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),
    UNIQUE(IdTipoHabitacion,IdAmenidad));
  IF OBJECT_ID('hab.HabitacionAmenidad','U') IS NULL
   CREATE TABLE hab.HabitacionAmenidad(IdHabitacionAmenidad INT IDENTITY PRIMARY KEY,
    IdHabitacion INT NOT NULL REFERENCES hab.Habitacion(IdHabitacion),
    IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),
    UNIQUE(IdHabitacion,IdAmenidad));
  IF OBJECT_ID('hab.sp_ConfigurarAmenidad','P') IS NULL
   EXEC(N'CREATE PROCEDURE hab.sp_ConfigurarAmenidad @IdAmenidad INT,@Asignar BIT,@IdTipoHabitacion INT=NULL,@IdHabitacion INT=NULL,@IdUsuario INT AS
   BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''E'';
    IF @IdHabitacion IS NULL OR @IdTipoHabitacion IS NOT NULL THROW 50930,N''Este procedimiento requiere una habitación.'',1;
    IF @Asignar=1 INSERT hab.HabitacionAmenidad(IdHabitacion,IdAmenidad) SELECT @IdHabitacion,@IdAmenidad
 WHERE NOT EXISTS(SELECT 1
 FROM hab.HabitacionAmenidad
 WHERE IdHabitacion=@IdHabitacion
 AND IdAmenidad=@IdAmenidad);
    ELSE DELETE hab.HabitacionAmenidad
 WHERE IdHabitacion=@IdHabitacion
 AND IdAmenidad=@IdAmenidad;
   END');
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(4,N'Compatibilidad incremental de catálogos de habitaciones');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
