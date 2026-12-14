/* 019 — App de huéspedes: llave digital del titular y vehículo pre-registrado.
   Requiere 018. sqlcmd -b -I -f 65001; una sola conexión. No cambia datos previos.
   - La llave digital es una fila más de hab.TarjetaHabitacion con código 'APP-...': la cerradura
     la valida con el mismo hab.sp_ValidarAcceso y Recepción la ve y revoca como cualquier tarjeta.
     Hay a lo sumo una llave de app activa por habitación y no cuenta en el límite de tarjetas físicas.
   - hab.VehiculoReserva guarda la placa que el titular anuncia desde la app. No ocupa espacio:
     el encargado sigue registrando la entrada real con hab.sp_RegistrarEntradaParqueo. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51900,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51901,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=19) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=18) THROW 51902,N'Aplique primero 018.',1;
IF OBJECT_ID('hab.TarjetaHabitacion','U') IS NULL OR OBJECT_ID('hab.EstanciaParqueo','U') IS NULL
   OR OBJECT_ID('hab.fn_NormalizarPlaca','FN') IS NULL OR OBJECT_ID('dbo.fn_AhoraCostaRica','FN') IS NULL
    THROW 51904,N'Faltan objetos de 012 o anteriores.',1;
IF EXISTS(SELECT 1 FROM hab.TarjetaHabitacion WHERE CodigoTarjeta LIKE 'APP-%')
    THROW 51905,N'Ya existen tarjetas con prefijo APP-: revise antes de continuar.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51903,N'Otra actualización está en curso.',1;
CREATE TABLE hab.VehiculoReserva(
    IdVehiculo    INT IDENTITY(1,1) CONSTRAINT PK_VehiculoReserva PRIMARY KEY,
    IdReserva     INT NOT NULL CONSTRAINT FK_VehiculoReserva_Reserva REFERENCES res.Reserva(IdReserva),
    Placa         VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL,
    TipoVehiculo  VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_VehiculoReserva_Tipo
                  CHECK (TipoVehiculo IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')),
    Descripcion   VARCHAR(60) COLLATE Modern_Spanish_CI_AS NULL,      -- marca, modelo o color
    RegistradoPor INT NOT NULL CONSTRAINT FK_VehiculoReserva_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaRegistro DATETIME2(0) NOT NULL CONSTRAINT DF_VehiculoReserva_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_VehiculoReserva_Placa UNIQUE (IdReserva, Placa),
    CONSTRAINT CK_VehiculoReserva_Placa CHECK (LEN(Placa) >= 2 AND Placa NOT LIKE '%[^A-Z0-9]%'));
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Tarjetas físicas: una por huésped. Llave de la app: una por habitación, aparte de las físicas
CREATE OR ALTER TRIGGER hab.trg_Tarjeta_Validar ON hab.TarjetaHabitacion AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(TokenQRHash) OR UPDATE(IdHabitacion) OR UPDATE(CodigoTarjeta))
        THROW 50043, N'Los datos de una tarjeta emitida no se modifican: revóquela y emita otra.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdTarjeta = i.IdTarjeta WHERE d.Estado <> 'ACTIVA' AND i.Estado = 'ACTIVA')
        THROW 50044, N'Una tarjeta revocada o expirada no puede reactivarse.', 1;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = i.IdReservaHabitacion
               JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE i.Estado = 'ACTIVA' AND (lin.IdHabitacion <> i.IdHabitacion OR lin.Estado <> 'ACTIVA' OR r.Estado <> 'CHECKIN'))
        THROW 50045, N'Solo se emiten tarjetas para habitaciones con check-in activo.', 1;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
               WHERE lin.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND (SELECT COUNT(*) FROM hab.TarjetaHabitacion t
                      WHERE t.IdReservaHabitacion = lin.IdReservaHabitacion AND t.Estado = 'ACTIVA'
                        AND t.CodigoTarjeta NOT LIKE 'APP-%') > lin.Adultos + lin.Ninos)
        THROW 50046, N'Ya existe una tarjeta activa por cada huésped de la habitación.', 1;
    IF EXISTS (SELECT 1 FROM hab.TarjetaHabitacion t
               WHERE t.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND t.Estado = 'ACTIVA' AND t.CodigoTarjeta LIKE 'APP-%'
               GROUP BY t.IdReservaHabitacion HAVING COUNT(*) > 1)
        THROW 50440, N'Ya hay una llave digital activa para esa habitación.', 1;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Llave digital: solo el titular, con check-in activo y para una habitación de su estadía de hoy.
   El backend genera el token y envía solo su SHA-256 (como hab.sp_EmitirTarjeta). Emitir otra
   revoca la anterior: así el titular la pasa a un teléfono nuevo y la del viejo deja de abrir. */
CREATE OR ALTER PROCEDURE hab.sp_EmitirLlaveCliente
    @IdReservaHabitacion INT, @TokenQRHash BINARY(32), @CodigoTarjeta VARCHAR(20), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT, @Estado VARCHAR(12), @EstadoLinea VARCHAR(10), @Desde DATE, @Hasta DATE, @IdTarjeta INT,
            @Hoy DATE = CONVERT(DATE, dbo.fn_AhoraCostaRica());
    IF @CodigoTarjeta IS NULL OR @CodigoTarjeta NOT LIKE 'APP-%' OR @TokenQRHash IS NULL
        THROW 50441, N'Datos de llave digital inválidos.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Cliente = r.IdCliente, @Estado = r.Estado, @EstadoLinea = lin.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta
        FROM res.ReservaHabitacion lin WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
        IF @Cliente IS NULL OR @Cliente <> @IdUsuario THROW 50020, N'La línea de reservación no existe.', 1;
        IF @Estado <> 'CHECKIN' THROW 50442, N'La llave digital se activa después del check-in en Recepción.', 1;
        IF @EstadoLinea <> 'ACTIVA' OR @Hoy < @Desde OR @Hoy >= @Hasta
            THROW 50443, N'Esa habitación no corresponde a su estadía de hoy.', 1;
        UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
        WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA' AND CodigoTarjeta LIKE 'APP-%';
        INSERT hab.TarjetaHabitacion(IdReservaHabitacion, IdHabitacion, CodigoTarjeta, TokenQRHash, ValidaDesde, ValidaHasta, EmitidaPor)
        SELECT lin.IdReservaHabitacion, lin.IdHabitacion, @CodigoTarjeta, @TokenQRHash, SYSDATETIME(),
               DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKOUT') AS INT), CAST(lin.FechaHasta AS DATETIME2(0))), @IdUsuario
        FROM res.ReservaHabitacion lin WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
        SET @IdTarjeta = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT @IdTarjeta AS IdTarjeta;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- El titular desactiva su llave (por ejemplo, perdió el teléfono y entró desde otro)
CREATE OR ALTER PROCEDURE hab.sp_RevocarLlaveCliente @IdTarjeta INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    UPDATE t SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
    FROM hab.TarjetaHabitacion t
    JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
    JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE t.IdTarjeta = @IdTarjeta AND t.CodigoTarjeta LIKE 'APP-%' AND r.IdCliente = @IdUsuario AND t.Estado = 'ACTIVA';
    IF @@ROWCOUNT = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM hab.TarjetaHabitacion t
                   JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
                   JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE t.IdTarjeta = @IdTarjeta AND t.CodigoTarjeta LIKE 'APP-%' AND r.IdCliente = @IdUsuario)
            THROW 50444, N'La llave digital ya no está activa.', 1;
        THROW 50445, N'La llave digital no existe.', 1;
    END
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Vehículo anunciado por el titular: uno por habitación de la reservación y solo mientras está vigente.
   La placa se normaliza igual que en la entrada real al parqueo */
CREATE OR ALTER PROCEDURE hab.sp_RegistrarVehiculoReserva
    @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12), @Descripcion VARCHAR(60) = NULL,
    @IdUsuario INT, @IdVehiculo INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT, @Estado VARCHAR(12), @Habitaciones INT;
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF @TipoVehiculo IS NULL OR @TipoVehiculo NOT IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')
        THROW 50446, N'Tipo de vehículo no válido.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Cliente = IdCliente, @Estado = Estado FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Cliente IS NULL OR @Cliente <> @IdUsuario THROW 50030, N'La reservación no existe.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN')
            THROW 50447, N'Solo puede registrar vehículos en reservaciones vigentes.', 1;
        IF EXISTS (SELECT 1 FROM hab.VehiculoReserva WHERE IdReserva = @IdReserva AND Placa = @Placa)
            THROW 50448, N'Ese vehículo ya está registrado en la reservación.', 1;
        SELECT @Habitaciones = COUNT(*) FROM res.ReservaHabitacion WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        IF (SELECT COUNT(*) FROM hab.VehiculoReserva WHERE IdReserva = @IdReserva) >= IIF(@Habitaciones < 1, 1, @Habitaciones)
            THROW 50449, N'Puede registrar un vehículo por habitación reservada.', 1;
        INSERT hab.VehiculoReserva(IdReserva, Placa, TipoVehiculo, Descripcion, RegistradoPor)
        VALUES (@IdReserva, @Placa, @TipoVehiculo, @Descripcion, @IdUsuario);
        SET @IdVehiculo = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Quitarlo: no mientras el vehículo esté dentro (su salida la registra el personal de parqueo)
CREATE OR ALTER PROCEDURE hab.sp_EliminarVehiculoReserva @IdVehiculo INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @Placa VARCHAR(10);
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdReserva = v.IdReserva, @Placa = v.Placa
        FROM hab.VehiculoReserva v WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Reserva r ON r.IdReserva = v.IdReserva
        WHERE v.IdVehiculo = @IdVehiculo AND r.IdCliente = @IdUsuario;
        IF @IdReserva IS NULL THROW 50205, N'El registro de parqueo no existe.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdReserva = @IdReserva AND Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'El vehículo está dentro del parqueo: su salida la registra el personal.', 1;
        DELETE hab.VehiculoReserva WHERE IdVehiculo = @IdVehiculo;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Vehículos de una reservación del titular, con su espacio si ya entró
CREATE OR ALTER PROCEDURE hab.sp_ListarVehiculosReserva @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND IdCliente = @IdUsuario)
        THROW 50030, N'La reservación no existe.', 1;
    SELECT v.IdVehiculo, v.Placa, v.TipoVehiculo, v.Descripcion, v.FechaRegistro,
           e.Codigo AS Espacio, e.Zona, ep.FechaEntrada
    FROM hab.VehiculoReserva v
    OUTER APPLY (SELECT TOP (1) x.IdEspacio, x.FechaEntrada FROM hab.EstanciaParqueo x
                 WHERE x.IdReserva = v.IdReserva AND x.Placa = v.Placa AND x.FechaSalida IS NULL) ep
    LEFT JOIN hab.EspacioParqueo e ON e.IdEspacio = ep.IdEspacio
    WHERE v.IdReserva = @IdReserva
    ORDER BY v.IdVehiculo;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Para el formulario de entrada: muestra los vehículos anunciados y también busca por esa placa
CREATE OR ALTER PROCEDURE hab.sp_BuscarReservasParqueo @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    DECLARE @PlacaTexto VARCHAR(20) = hab.fn_NormalizarPlaca(@Texto);
    SELECT TOP (30) r.IdReserva, r.CodigoReserva, r.Estado, r.FechaEntrada, r.FechaSalida,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, hb.Habitaciones,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo x WHERE x.IdReserva = r.IdReserva AND x.FechaSalida IS NULL) AS VehiculosDentro,
           vr.Vehiculos AS VehiculosAnunciados
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado = 'ACTIVA') hb
    OUTER APPLY (SELECT STRING_AGG(CONCAT(v.Placa, ' ', v.TipoVehiculo, IIF(v.Descripcion IS NULL, '', CONCAT(' (', v.Descripcion, ')'))), ', ')
                        WITHIN GROUP (ORDER BY v.IdVehiculo) AS Vehiculos
                 FROM hab.VehiculoReserva v WHERE v.IdReserva = r.IdReserva) vr
    WHERE r.Estado IN ('CONFIRMADA','CHECKIN')
      AND (@Texto IS NULL OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%')
           OR hb.Habitaciones LIKE CONCAT('%', @Texto, '%')
           OR (LEN(@PlacaTexto) >= 2 AND EXISTS (SELECT 1 FROM hab.VehiculoReserva v
                                                 WHERE v.IdReserva = r.IdReserva AND v.Placa LIKE CONCAT('%', @PlacaTexto, '%'))))
    ORDER BY IIF(r.Estado = 'CHECKIN', 0, 1), r.FechaEntrada, r.IdReserva;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    -- Escrituras solo por los procedimientos; la lectura ya la da el SELECT sobre el esquema hab
    DENY INSERT, UPDATE, DELETE ON hab.VehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_EmitirLlaveCliente TO rol_api;
    GRANT EXECUTE ON hab.sp_RevocarLlaveCliente TO rol_api;
    GRANT EXECUTE ON hab.sp_RegistrarVehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_EliminarVehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_ListarVehiculosReserva TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(19,N'Llave digital del titular y vehículo pre-registrado');
COMMIT;
GO
SET NOEXEC OFF;
GO
