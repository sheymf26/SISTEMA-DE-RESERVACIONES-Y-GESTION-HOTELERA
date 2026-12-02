-- Ejecutar manualmente sobre HotelDB. No modifica los objetos del script aprobado.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @Resultado INT;
    EXEC @Resultado = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones',
        @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
    IF @Resultado < 0 THROW 50900, N'No se pudo bloquear la actualización del esquema.', 1;
    IF OBJECT_ID(N'hab.Habitacion', N'U') IS NULL
        THROW 50901, N'Falta la base aprobada. Ejecute primero HotelDB_Proyecto.sql únicamente en una instalación nueva.', 1;

    IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL
        CREATE TABLE dbo.VersionEsquema (
            Version INT NOT NULL CONSTRAINT PK_VersionEsquema PRIMARY KEY,
            Nombre NVARCHAR(150) NOT NULL,
            FechaAplicacion DATETIME2(0) NOT NULL CONSTRAINT DF_VersionEsquema_Fecha DEFAULT SYSUTCDATETIME()
        );

    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 1)
    BEGIN
        -- Si un objeto con este nombre ya existe sin versión, exigir revisión, no asumir compatibilidad.
        IF OBJECT_ID(N'hab.HabitacionFoto', N'U') IS NOT NULL
            THROW 50902, N'HabitacionFoto ya existe sin versión registrada. Revise su compatibilidad antes de continuar.', 1;

        CREATE TABLE hab.HabitacionFoto (
            IdFoto INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HabitacionFoto PRIMARY KEY,
            IdHabitacion INT NOT NULL,
            RutaArchivo VARCHAR(100) NOT NULL,
            EsPrincipal BIT NOT NULL CONSTRAINT DF_HabitacionFoto_Principal DEFAULT 0,
            OrdenVisualizacion INT NOT NULL CONSTRAINT DF_HabitacionFoto_Orden DEFAULT 0,
            FechaRegistro DATETIME2(0) NOT NULL CONSTRAINT DF_HabitacionFoto_Fecha DEFAULT SYSUTCDATETIME(),
            CONSTRAINT FK_HabitacionFoto_Habitacion FOREIGN KEY (IdHabitacion) REFERENCES hab.Habitacion(IdHabitacion),
            CONSTRAINT UQ_HabitacionFoto_Ruta UNIQUE (RutaArchivo),
            CONSTRAINT CK_HabitacionFoto_Orden CHECK (OrdenVisualizacion >= 0),
            CONSTRAINT CK_HabitacionFoto_Ruta CHECK (RutaArchivo NOT LIKE '%/%' AND RutaArchivo NOT LIKE '%\%' AND RutaArchivo NOT LIKE '%:%')
        );
        CREATE UNIQUE INDEX UX_HabitacionFoto_Principal ON hab.HabitacionFoto(IdHabitacion) WHERE EsPrincipal = 1;
        CREATE INDEX IX_HabitacionFoto_Orden ON hab.HabitacionFoto(IdHabitacion, OrdenVisualizacion, IdFoto);
        INSERT dbo.VersionEsquema(Version, Nombre) VALUES (1, N'Habitaciones: fotografías');
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
