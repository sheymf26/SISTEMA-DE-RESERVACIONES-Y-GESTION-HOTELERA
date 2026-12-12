/* 013 — Pago completo antes del check-in.
   Requiere la versión 012. No actualiza reservaciones ni pagos existentes.
   Ejecutar con sqlcmd -b en una sola conexión; el procedimiento y el registro de versión
   forman una transacción. Una ejecución posterior, con 013 registrada, no hace cambios. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF DB_NAME() <> N'HotelDB'
    THROW 51300, N'La migración 013 solo puede aplicarse a HotelDB.', 1;
IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL
    THROW 51301, N'No existe dbo.VersionEsquema.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 13)
BEGIN
    PRINT N'La versión 013 ya está aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12)
    THROW 51302, N'Debe aplicar primero la versión 012.', 1;
IF OBJECT_ID(N'res.Reserva', N'U') IS NULL OR OBJECT_ID(N'hab.Habitacion', N'U') IS NULL
    THROW 51303, N'Faltan las tablas de reservaciones o habitaciones.', 1;
IF COL_LENGTH(N'res.Reserva', N'Total') IS NULL OR COL_LENGTH(N'res.Reserva', N'MontoPagado') IS NULL
    THROW 51304, N'Faltan los importes de la reservación.', 1;
IF OBJECT_ID(N'hab.sp_CheckIn', N'P') IS NULL
    THROW 51305, N'Falta el procedimiento de check-in esperado.', 1;
BEGIN TRANSACTION;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
                                   @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51306, N'Otra actualización está en curso.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckIn @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'E';

    DECLARE @Estado VARCHAR(12), @Entrada DATE, @Salida DATE,
            @Total DECIMAL(12,2), @Pagado DECIMAL(12,2), @Saldo DECIMAL(12,2),
            @Hoy DATE = CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC'
                             AT TIME ZONE 'Central America Standard Time' AS DATE);
    BEGIN TRY
        BEGIN TRANSACTION;
        -- El bloqueo de esta fila también serializa las actualizaciones del saldo hechas por el trigger de pagos.
        SELECT @Estado = Estado, @Entrada = FechaEntrada, @Salida = FechaSalida,
               @Total = Total, @Pagado = MontoPagado
        FROM res.Reserva WITH (UPDLOCK, HOLDLOCK)
        WHERE IdReserva = @IdReserva;

        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @Estado <> 'CONFIRMADA'
            THROW 50040, N'Solo se hace check-in de reservaciones confirmadas.', 1;
        SET @Saldo = @Total - @Pagado;
        IF @Saldo > 0
        BEGIN
            DECLARE @Mensaje NVARCHAR(2048) = CONCAT(
                N'No es posible realizar el check-in. La reservación tiene un saldo pendiente de ₡',
                FORMAT(@Saldo, N'N2', N'es-CR'), N'.');
            THROW 50043, @Mensaje, 1;
        END;
        IF @Hoy < @Entrada OR @Hoy >= @Salida
            THROW 50041, N'El check-in solo puede hacerse dentro de las fechas reservadas.', 1;
        IF EXISTS (
            SELECT 1 FROM res.ReservaHabitacion lin
            JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
            WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA'
              AND lin.FechaDesde <= @Hoy AND h.Estado <> 'DISPONIBLE')
            THROW 50042, N'Alguna habitación asignada no está lista. Asigne otra con el cambio de habitación.', 1;

        UPDATE res.Reserva SET Estado = 'CHECKIN', FechaModificacion = SYSDATETIME()
        WHERE IdReserva = @IdReserva;
        UPDATE h SET Estado = 'OCUPADA'
        FROM hab.Habitacion h
        JOIN res.ReservaHabitacion lin ON lin.IdHabitacion = h.IdHabitacion
        WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA' AND lin.FechaDesde <= @Hoy;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos + lin.Ninos AS Personas
    FROM res.ReservaHabitacion lin
    JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
    WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA';
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
INSERT dbo.VersionEsquema(Version, Nombre)
VALUES (13, N'Check-in con pago completo y fecha operativa de Costa Rica');
COMMIT TRANSACTION;
PRINT N'013 aplicada.';
GO
SET NOEXEC OFF;
GO
