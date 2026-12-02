-- Conserva el DENY sobre el bloqueo interno de Reservas: solo lo invoca este procedimiento autorizado.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRAN;
    DECLARE @bloqueo INT;
    EXEC @bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',
        @LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
    IF @bloqueo<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=8)
        THROW 50903,N'Aplique primero la actualización 008.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=9)
    BEGIN
        IF OBJECT_ID('hab.sp_ObtenerHabitacionParaEditar','P') IS NOT NULL
            THROW 50904,N'Existe un procedimiento sin versión registrada; revisar antes de continuar.',1;
        EXEC sys.sp_executesql N'CREATE PROCEDURE hab.sp_ObtenerHabitacionParaEditar
            @IdHabitacion INT,@IdUsuario INT AS
        BEGIN
            SET NOCOUNT ON;
            IF @@TRANCOUNT=0 THROW 50905,N''La edición requiere una transacción.'',1;
            EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''E'';
            EXEC res.sp_BloquearDisponibilidad;
            SELECT * FROM hab.Habitacion WITH (UPDLOCK,HOLDLOCK) WHERE IdHabitacion=@IdHabitacion;
        END';
        INSERT dbo.VersionEsquema(Version,Nombre)
        VALUES(9,N'Edición de habitaciones compatible con permisos mínimos');
    END;
    COMMIT;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK;
    THROW;
END CATCH;
GO
