-- Adaptación mínima del login/JWT existente al DENY de lectura/escritura en seg.
-- No concede permisos nuevos al rol_api ni modifica los procedimientos aprobados.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @Resultado INT;
    EXEC @Resultado = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones',
        @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
    IF @Resultado < 0 THROW 50900, N'No se pudo bloquear la actualización.', 1;
    IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL
        THROW 50903, N'Aplique primero las actualizaciones anteriores.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 2)
        THROW 50903, N'Aplique primero la actualización 002.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 3)
    BEGIN
        IF OBJECT_ID(N'seg.sp_ObtenerUsuarioPorId', N'P') IS NOT NULL
           OR OBJECT_ID(N'seg.sp_ObtenerEstadoSesion', N'P') IS NOT NULL
           OR OBJECT_ID(N'seg.sp_ActualizarPassword', N'P') IS NOT NULL
            THROW 50904, N'Existen procedimientos de sesión sin versión registrada. Revise antes de continuar.', 1;
        EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerUsuarioPorId @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Login VARCHAR(50) = (SELECT NombreUsuario FROM seg.Usuario WHERE IdUsuario = @IdUsuario);
    IF @Login IS NOT NULL EXEC seg.sp_ObtenerUsuarioLogin @Login;
END;';

        EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerEstadoSesion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SecurityStamp, Activo FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END;';

        EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ActualizarPassword @IdUsuario INT, @PasswordHash VARCHAR(255), @DebeCambiar BIT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seg.Usuario SET PasswordHash = @PasswordHash, DebeCambiarPassword = @DebeCambiar
    WHERE IdUsuario = @IdUsuario AND Activo = 1;
    IF @@ROWCOUNT <> 1 THROW 50110, N''La cuenta no está disponible.'', 1;
    -- El trigger original conserva la rotación de SecurityStamp y la revocación.
END;';
        INSERT dbo.VersionEsquema(Version, Nombre) VALUES (3, N'Sesión compatible con rol_api');
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

