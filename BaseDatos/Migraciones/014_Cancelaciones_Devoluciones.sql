/* 014: política versionada, aceptación y devolución separada de la cancelación.
   Preparada para HotelDB con 013. Ejecutar con sqlcmd -b -I -f 65001 en una conexión.
   Las reservas existentes conservan NULL = versión 1 (catálogo legado congelado).
   No se actualizan registros de reservas, pagos, cancelaciones ni credenciales existentes.
   PROCESADA significa registro financiero interno, nunca transferencia bancaria. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF DB_NAME() <> N'HotelDB' THROW 51400, N'Base no reconocida.', 1;
IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL THROW 51401, N'Falta el historial de versiones.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 14)
BEGIN
    PRINT N'014 ya aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 13)
    THROW 51402, N'Aplique primero 013.', 1;
BEGIN TRANSACTION;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
    @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51403, N'Otra actualización está en curso.', 1;
SELECT (SELECT COUNT_BIG(*) FROM res.Reserva) Reservas, (SELECT COUNT_BIG(*) FROM res.Pago) Pagos,
       (SELECT COUNT_BIG(*) FROM res.Cancelacion) Cancelaciones, (SELECT COUNT_BIG(*) FROM hab.Habitacion) Habitaciones
INTO #Control014;

-- Expansión compatible: los clientes antiguos conservan política 1 mientras V2 no se active.
-- La API no puede activar/desactivar esta transición. La activación es manual y posterior a publicar/verificar ambos componentes.
CREATE TABLE res.ActivacionPoliticaCancelacion(
 Id TINYINT NOT NULL CONSTRAINT PK_ActivacionPolitica PRIMARY KEY CONSTRAINT CK_ActivacionPolitica_Unica CHECK(Id=1),
 Activa BIT NOT NULL CONSTRAINT DF_ActivacionPolitica_Activa DEFAULT 0,
 FechaPreparacionUtc DATETIME2(0) NOT NULL CONSTRAINT DF_ActivacionPolitica_Preparada DEFAULT SYSUTCDATETIME(),
 FechaActivacionUtc DATETIME2(0) NULL,ShaBackend CHAR(40) NULL,ShaFrontend CHAR(40) NULL,EjecutadaPor SYSNAME NULL,
 CONSTRAINT CK_ActivacionPolitica_Evidencia CHECK((Activa=0 AND FechaActivacionUtc IS NULL AND ShaBackend IS NULL AND ShaFrontend IS NULL AND EjecutadaPor IS NULL)
 OR(Activa=1 AND FechaActivacionUtc IS NOT NULL AND ShaBackend IS NOT NULL AND ShaFrontend IS NOT NULL AND EjecutadaPor IS NOT NULL)));
INSERT res.ActivacionPoliticaCancelacion(Id,Activa) VALUES(1,0);

CREATE TABLE res.VersionPoliticaCancelacion(
    Version INT NOT NULL CONSTRAINT PK_VersionPoliticaCancelacion PRIMARY KEY,
    Codigo VARCHAR(40) NOT NULL CONSTRAINT UQ_VersionPoliticaCancelacion UNIQUE,
    Descripcion NVARCHAR(2000) NOT NULL,
    DescuentoFrecuente DECIMAL(5,2) NOT NULL,
    FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
INSERT res.VersionPoliticaCancelacion(Version, Codigo, Descripcion, DescuentoFrecuente)
VALUES (1, 'LEGADO_012', N'Condiciones anteriores, conservadas para reservaciones existentes.',
        CAST(dbo.fn_Param('PCT_DESC_PENALIZACION_FRECUENTE') AS DECIMAL(5,2))),
       (2, 'PROGRESIVA_2026', N'Primera hora inclusive: 0 %. Después: hasta 48 horas del ingreso, 100 %; más de 48 horas y menos de 8 días, 90 %; de 8 a menos de 15 días, 60 %; de 15 a 30 días inclusive, 40 %. A más de 30 días: hasta 24 horas inclusive desde la creación, 5 %; después, 10 %. Porcentaje sobre dinero recibido menos devoluciones anteriores. La cancelación no genera deuda adicional. No se aplica después del check-in.', 0);
CREATE TABLE res.TramoPoliticaLegado(
    IdPolitica INT NOT NULL CONSTRAINT PK_TramoPoliticaLegado PRIMARY KEY,
    Nombre VARCHAR(80) NOT NULL, HorasMinimas INT NOT NULL,
    PorcentajePenalizacion DECIMAL(5,2) NOT NULL
);
INSERT res.TramoPoliticaLegado SELECT IdPolitica, Nombre, HorasMinimas, PorcentajePenalizacion
FROM res.PoliticaCancelacion WHERE Activa = 1;
IF NOT EXISTS (SELECT 1 FROM res.TramoPoliticaLegado WHERE HorasMinimas = 0)
    THROW 51404, N'La política histórica no cubre la cancelación inmediata.', 1;
ALTER TABLE res.Reserva ADD VersionPoliticaCancelacion INT NULL,
    FechaCreacionPoliticaUtc DATETIME2(0) NULL, FechaCheckInPoliticaUtc DATETIME2(0) NULL;
ALTER TABLE res.Reserva ADD CONSTRAINT FK_Reserva_VersionPolitica FOREIGN KEY(VersionPoliticaCancelacion)
    REFERENCES res.VersionPoliticaCancelacion(Version);
CREATE TABLE res.AceptacionPoliticaCancelacion(
    IdReserva INT NOT NULL CONSTRAINT PK_AceptacionPoliticaCancelacion PRIMARY KEY
        CONSTRAINT FK_Aceptacion_Reserva REFERENCES res.Reserva(IdReserva),
    Version INT NOT NULL CONSTRAINT FK_Aceptacion_Version REFERENCES res.VersionPoliticaCancelacion(Version),
    IdCliente INT NOT NULL CONSTRAINT FK_Aceptacion_Cliente REFERENCES res.Cliente(IdCliente),
    IdUsuario INT NOT NULL CONSTRAINT FK_Aceptacion_Usuario REFERENCES seg.Usuario(IdUsuario),
    Canal VARCHAR(10) NOT NULL, Evidencia VARCHAR(120) NOT NULL,
    FechaUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
CREATE TABLE res.DevolucionCancelacion(
    IdDevolucion INT IDENTITY(1,1) CONSTRAINT PK_DevolucionCancelacion PRIMARY KEY,
    IdCancelacion INT NOT NULL CONSTRAINT UQ_DevolucionCancelacion UNIQUE
        CONSTRAINT FK_Devolucion_Cancelacion REFERENCES res.Cancelacion(IdCancelacion),
    MaximoReembolsable DECIMAL(12,2) NOT NULL,
    Metodo VARCHAR(15) NOT NULL,
    Estado VARCHAR(12) NOT NULL CONSTRAINT DF_DevolucionEstado DEFAULT 'PENDIENTE',
    MontoProcesado DECIMAL(12,2) NULL,
    IdPago INT NULL CONSTRAINT FK_Devolucion_Pago REFERENCES res.Pago(IdPago),
    IdUsuarioProceso INT NULL CONSTRAINT FK_Devolucion_Usuario REFERENCES seg.Usuario(IdUsuario),
    Motivo VARCHAR(500) NULL, FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    FechaProcesoUtc DATETIME2(0) NULL,
    CONSTRAINT CK_DevolucionMaximo CHECK (MaximoReembolsable > 0),
    CONSTRAINT CK_DevolucionMetodo CHECK (Metodo IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE')),
    CONSTRAINT CK_DevolucionEstado CHECK (Estado IN ('PENDIENTE','PROCESADA','RECHAZADA','FALLIDA')),
    CONSTRAINT CK_DevolucionProceso CHECK (
        (Estado = 'PROCESADA' AND IdPago IS NOT NULL AND MontoProcesado > 0 AND MontoProcesado <= MaximoReembolsable
            AND IdUsuarioProceso IS NOT NULL AND FechaProcesoUtc IS NOT NULL AND Motivo IS NOT NULL)
        OR (Estado <> 'PROCESADA' AND IdPago IS NULL AND MontoProcesado IS NULL))
);
CREATE UNIQUE INDEX UX_DevolucionPago ON res.DevolucionCancelacion(IdPago) WHERE IdPago IS NOT NULL;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_PorcentajeCancelacionV2(@Creada DATETIME2(0), @Cancelada DATETIME2(0), @CheckIn DATETIME2(0))
RETURNS DECIMAL(5,2)
AS
BEGIN
    RETURN CASE WHEN @Cancelada <= DATEADD(HOUR, 1, @Creada) THEN 0
                WHEN @Cancelada >= DATEADD(HOUR, -48, @CheckIn) THEN 100
                WHEN @Cancelada > DATEADD(DAY, -8, @CheckIn) THEN 90
                WHEN @Cancelada > DATEADD(DAY, -15, @CheckIn) THEN 60
                WHEN @Cancelada >= DATEADD(DAY, -30, @CheckIn) THEN 40
                WHEN @Cancelada <= DATEADD(HOUR, 24, @Creada) THEN 5
                ELSE 10 END;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_CalculoCancelacion(@IdReserva INT, @Fecha DATETIME2(0))
RETURNS TABLE
AS RETURN
WITH b AS (
    SELECT r.*, c.EsFrecuente, COALESCE(r.VersionPoliticaCancelacion, 1) AS VersionPolitica,
           COALESCE(r.FechaCheckInPoliticaUtc,
               DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT), CAST(r.FechaEntrada AS DATETIME2(0)))) AS CheckInPolitica,
           -- SUM devuelve DECIMAL(38,2). Acotar antes de restar evita que SQL reduzca la escala y pierda centavos.
           CAST(ISNULL(p.Recibido, 0) AS DECIMAL(18,2)) AS TotalRecibido,
           CAST(ISNULL(p.Devuelto, 0) AS DECIMAL(18,2)) AS DevolucionesAnteriores
    FROM res.Reserva r JOIN res.Cliente c ON c.IdCliente = r.IdCliente
    OUTER APPLY (SELECT SUM(CASE WHEN TipoMovimiento <> 'REEMBOLSO' THEN Monto ELSE 0 END) Recibido,
                        SUM(CASE WHEN TipoMovimiento = 'REEMBOLSO' THEN Monto ELSE 0 END) Devuelto
                 FROM res.Pago WHERE IdReserva = r.IdReserva AND Anulado = 0) p
    WHERE r.IdReserva = @IdReserva
), k AS (
    SELECT b.*, pol.IdPolitica,
           CASE WHEN VersionPolitica = 1 THEN pol.Nombre ELSE v.Descripcion END AS Politica,
           CAST(CASE WHEN VersionPolitica = 1 THEN pol.PorcentajePenalizacion
                ELSE res.fn_PorcentajeCancelacionV2(FechaCreacionPoliticaUtc, @Fecha, CheckInPolitica) END AS DECIMAL(5,2)) AS PorcentajePenalizacion,
           v.DescuentoFrecuente
    FROM b JOIN res.VersionPoliticaCancelacion v ON v.Version = b.VersionPolitica
    OUTER APPLY (SELECT TOP (1) * FROM res.TramoPoliticaLegado
                 WHERE HorasMinimas <= CASE WHEN @Fecha > CheckInPolitica THEN 0 ELSE DATEDIFF(HOUR, @Fecha, CheckInPolitica) END
                 ORDER BY HorasMinimas DESC) pol
), m AS (
    SELECT k.*, CAST(PorcentajePenalizacion * CASE WHEN VersionPolitica = 1 AND EsFrecuente = 1
              THEN (100 - DescuentoFrecuente) / 100 ELSE 1 END AS DECIMAL(5,2)) AS PorcentajeAplicado
    FROM k
)
SELECT IdReserva, DATEDIFF(HOUR, @Fecha, CheckInPolitica) AS HorasAntelacion,
       CASE WHEN VersionPolitica = 1 THEN IdPolitica END AS IdPolitica, Politica, PorcentajePenalizacion,
       EsFrecuente, PorcentajeAplicado, CAST(TotalRecibido - DevolucionesAnteriores AS DECIMAL(12,2)) AS MontoPagado,
       CAST(ROUND((TotalRecibido - DevolucionesAnteriores) * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2)) AS MontoRetenido,
       CAST((TotalRecibido - DevolucionesAnteriores) - ROUND((TotalRecibido - DevolucionesAnteriores) * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2)) AS MontoReembolso,
       VersionPolitica, Total AS TotalReserva, TotalRecibido, DevolucionesAnteriores
FROM m;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_PoliticaCancelacionActual
AS
BEGIN
    SET NOCOUNT ON;
    SELECT Version, Codigo, Descripcion, CONVERT(BIT,(SELECT Activa FROM res.ActivacionPoliticaCancelacion WHERE Id=1)) AceptacionObligatoria
    FROM res.VersionPoliticaCancelacion WHERE Version = 2;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_SimularCancelacion @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva) THROW 50030, N'La reservación no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50032, N'Solo se calcula la cancelación de una reserva pendiente o confirmada, antes del check-in.', 1;
    DECLARE @Ahora DATETIME2(0) = CASE WHEN EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
        THEN SYSUTCDATETIME() ELSE SYSDATETIME() END;
    SELECT *, MontoReembolso AS MaximoReembolsable FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ConsultarDevolucionCancelacion @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT d.IdDevolucion, d.Estado, d.MaximoReembolsable, d.MontoProcesado, d.Metodo,
           d.Motivo, d.FechaRegistroUtc, d.FechaProcesoUtc, CAST('REGISTRO_INTERNO' AS VARCHAR(20)) AS Naturaleza
    FROM res.Cancelacion c JOIN res.DevolucionCancelacion d ON d.IdCancelacion = c.IdCancelacion
    WHERE c.IdReserva = @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CondicionesPoliticaReserva @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT v.Version, v.Codigo, v.Descripcion, a.FechaUtc AS FechaAceptacionUtc, a.Evidencia, a.IdUsuario
    FROM res.Reserva r JOIN res.VersionPoliticaCancelacion v ON v.Version = COALESCE(r.VersionPoliticaCancelacion, 1)
    LEFT JOIN res.AceptacionPoliticaCancelacion a ON a.IdReserva = r.IdReserva
    WHERE r.IdReserva = @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ProcesarDevolucionCancelacion
    @IdReserva INT, @IdUsuario INT, @Motivo VARCHAR(500), @Monto DECIMAL(12,2) = NULL,
    @Estado VARCHAR(12) = 'PROCESADA'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @Estado NOT IN ('PROCESADA','FALLIDA','RECHAZADA') THROW 50300, N'Estado de devolución inválido.', 1;
    IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50301, N'Indique el motivo y la evidencia del registro interno.', 1;
    DECLARE @Id INT, @Actual VARCHAR(12), @Maximo DECIMAL(12,2), @Pagado DECIMAL(12,2), @Metodo VARCHAR(15), @IdPago INT;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Pagado = MontoPagado FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Pagado IS NULL THROW 50030, N'La reservación no existe.', 1;
        SELECT @Id = d.IdDevolucion, @Actual = d.Estado, @Maximo = d.MaximoReembolsable, @Metodo = d.Metodo
        FROM res.DevolucionCancelacion d WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Cancelacion c ON c.IdCancelacion = d.IdCancelacion WHERE c.IdReserva = @IdReserva;
        IF @Id IS NULL THROW 50302, N'No existe saldo disponible para devolución por cancelación.', 1;
        IF @Actual IN ('PROCESADA','RECHAZADA') THROW 50303, N'La devolución ya está finalizada: no se procesa nuevamente.', 1;
        IF @Estado = 'PROCESADA'
        BEGIN
            SET @Monto = COALESCE(@Monto, @Maximo);
            IF @Monto <= 0 THROW 50304, N'El monto de devolución debe ser mayor que cero.', 1;
            IF @Monto > @Maximo OR @Monto > @Pagado
            BEGIN
                DECLARE @Mensaje NVARCHAR(2048) = CONCAT(N'El monto solicitado supera el máximo reembolsable de ₡',
                    FORMAT(IIF(@Maximo < @Pagado, @Maximo, @Pagado), 'N2', 'es-CR'), N'.');
                THROW 50305, @Mensaje, 1;
            END;
            IF @Monto < @Maximo AND adm.fn_EsJefe(@IdUsuario) = 0
                THROW 50306, N'Solo el Jefe General puede reducir la devolución, con justificación.', 1;
            INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
            VALUES (@IdReserva, 'REEMBOLSO', @Metodo, @Monto, CONCAT('DEV-CANCEL-', @Id), @IdUsuario);
            SET @IdPago = SCOPE_IDENTITY();
        END;
        IF @Estado = 'RECHAZADA' AND adm.fn_EsJefe(@IdUsuario) = 0
            THROW 50306, N'Solo el Jefe General puede rechazar una devolución con justificación.', 1;
        UPDATE res.DevolucionCancelacion SET Estado = @Estado,
            MontoProcesado = CASE WHEN @Estado = 'PROCESADA' THEN @Monto END, IdPago = @IdPago,
            IdUsuarioProceso = @IdUsuario, Motivo = LTRIM(RTRIM(@Motivo)), FechaProcesoUtc = SYSUTCDATETIME()
        WHERE IdDevolucion = @Id;
        INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosNuevos, IdUsuario)
        VALUES ('res.DevolucionCancelacion', 'UPDATE', @Id,
            (SELECT @IdReserva AS IdReserva, @Estado AS Estado, @Monto AS Monto, @Maximo AS Maximo,
                    @Motivo AS Motivo, 'REGISTRO_INTERNO' AS Naturaleza FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), @IdUsuario);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION; THROW; END CATCH;
    EXEC res.sp_ConsultarDevolucionCancelacion @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        SELECT @Activada=Activa FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
        IF @AceptaPolitica=1 AND @VersionPoliticaAceptada=2 SET @VersionNueva=2;
        ELSE IF @Activada=0 AND @VersionPoliticaAceptada IS NULL AND ISNULL(@AceptaPolitica,0)=0 SET @VersionNueva=1;
        ELSE THROW 50310,N'Debe aceptar o comunicar la política de cancelaciones vigente (versión 2).',1;
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        SET @CreacionUtc = SYSUTCDATETIME();
        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor, VersionPoliticaCancelacion, FechaCreacionPoliticaUtc, FechaCheckInPoliticaUtc)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario, @VersionNueva,
                IIF(@VersionNueva=2,@CreacionUtc,NULL),IIF(@VersionNueva=2,@CheckInUtc,NULL));
        SET @IdReserva = SCOPE_IDENTITY();
        IF @VersionNueva=2 INSERT res.AceptacionPoliticaCancelacion(IdReserva, Version, IdCliente, IdUsuario, Canal, Evidencia, FechaUtc)
        VALUES (@IdReserva, 2, @IdCliente, @IdUsuario, @Canal,
            IIF(@Canal = 'RECEPCION', 'EMPLEADO_CONFIRMA_COMUNICACION_VERBAL', 'CLIENTE_ACEPTA_EXPRESAMENTE'), @CreacionUtc);

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', FORMAT(r.Total, 'N2'), N'. Anticipo requerido: ', FORMAT(r.AnticipoRequerido, 'N2'),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT, @VersionPoliticaAceptada = @VersionPoliticaAceptada, @AceptaPolitica = @AceptaPolitica;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA', @IdSolicitudAprobacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200), @PctExc DECIMAL(5,2);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica NVARCHAR(2000), PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @IdSolicitudAprobacion IS NOT NULL AND @IdClienteSolicitante IS NOT NULL THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50301, N'Indique el motivo de la cancelación.', 1;
        IF @MetodoReembolso NOT IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE') THROW 50274, N'Método de devolución inválido.', 1;
        IF EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
            SET @Ahora = SYSUTCDATETIME();
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        -- 012 (inicio)
        IF @IdSolicitudAprobacion IS NOT NULL
        BEGIN
            SELECT @PctExc = CAST(JSON_VALUE(Datos, '$.PorcentajePenalizacion') AS DECIMAL(5,2))
            FROM adm.SolicitudAprobacion
            WHERE IdSolicitud = @IdSolicitudAprobacion AND Tipo = 'CANCELACION_EXCEPCIONAL' AND IdEntidad = @IdReserva
              AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
            IF @PctExc IS NULL THROW 50278, N'La aprobación indicada no corresponde a esta cancelación o ya se usó.', 1;
            UPDATE @Calc SET PorcentajeAplicado = @PctExc,
                             MontoRetenido = ROUND(MontoPagado * @PctExc / 100, 2),
                             MontoReembolso = MontoPagado - ROUND(MontoPagado * @PctExc / 100, 2)
            WHERE @PctExc < PorcentajeAplicado;
        END
        -- 012 (fin)

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.DevolucionCancelacion(IdCancelacion, MaximoReembolsable, Metodo)
        SELECT c.IdCancelacion, k.MontoReembolso, @MetodoReembolso
        FROM res.Cancelacion c CROSS JOIN @Calc k
        WHERE c.IdReserva = @IdReserva AND k.MontoReembolso > 0;
        INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosNuevos, IdUsuario)
        SELECT 'res.DevolucionCancelacion', 'INSERT', d.IdDevolucion,
            (SELECT @IdReserva AS IdReserva, d.MaximoReembolsable, d.Estado, 'REGISTRO_INTERNO' AS Naturaleza
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), @IdUsuario
        FROM res.DevolucionCancelacion d JOIN res.Cancelacion c ON c.IdCancelacion = d.IdCancelacion
        WHERE c.IdReserva = @IdReserva;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', FORMAT(k.MontoPagado, 'N2'), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      FORMAT(k.MontoRetenido, 'N2'), N'). Devolución pendiente de registro interno: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1 AND COALESCE(r.VersionPoliticaCancelacion, 1) = 1,
                          N' Se aplicó el beneficio de cliente frecuente de la política histórica.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT k.*, COALESCE(r.VersionPoliticaCancelacion, 1) AS VersionPolitica, r.Total AS TotalReserva,
           p.TotalRecibido, p.DevolucionesAnteriores, k.MontoReembolso AS MaximoReembolsable,
           CASE WHEN k.MontoReembolso > 0 THEN 'PENDIENTE' ELSE 'SIN_DEVOLUCION' END AS EstadoDevolucion
    FROM @Calc k CROSS JOIN res.Reserva r
    OUTER APPLY (SELECT SUM(CASE WHEN TipoMovimiento <> 'REEMBOLSO' THEN Monto ELSE 0 END) AS TotalRecibido,
                        SUM(CASE WHEN TipoMovimiento = 'REEMBOLSO' THEN Monto ELSE 0 END) AS DevolucionesAnteriores
                 FROM res.Pago WHERE IdReserva = @IdReserva AND Anulado = 0) p
    WHERE r.IdReserva = @IdReserva;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @TipoMovimiento = 'REEMBOLSO' AND EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'Utilice el procesamiento de devolución de la cancelación: no se permite un reembolso paralelo.', 1;
    -- 012 (inicio)
    IF @TipoMovimiento = 'REEMBOLSO' AND adm.fn_EsJefe(@IdUsuario) = 0 AND EXISTS (
           SELECT 1 FROM res.Reserva r
           WHERE r.IdReserva = @IdReserva AND r.Estado <> 'EXPIRADA'
             AND (r.Estado IN ('CANCELADA','NO_SHOW') OR @Monto > IIF(r.MontoPagado > r.Total, r.MontoPagado - r.Total, 0)))
        THROW 50277, N'Esta devolución supera el saldo a favor del cliente: solicítela como devolución excepcional para que la apruebe el Jefe General.', 1;
    -- 012 (fin)
    BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @ReservaBloqueada INT;
    SELECT @ReservaBloqueada = IdReserva FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
    IF @ReservaBloqueada IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @TipoMovimiento = 'REEMBOLSO' AND EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'Utilice el procesamiento de devolución de la cancelación: no se permite un reembolso paralelo.', 1;
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_SolicitarDevolucionExcepcional
    @IdReserva INT, @Monto DECIMAL(12,2), @Metodo VARCHAR(15), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'La devolución de una cancelación se procesa por su saldo pendiente; no se aumenta por excepción.', 1;
    IF @Metodo NOT IN ('SINPE','TRANSFERENCIA','TARJETA','EFECTIVO') THROW 50274, N'Método de devolución inválido.', 1;
    IF @Monto IS NULL OR @Monto <= 0 THROW 50276, N'El monto de la devolución debe ser mayor a cero.', 1;
    SELECT @Codigo = CodigoReserva, @Pagado = MontoPagado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Codigo IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Monto > @Pagado THROW 50276, N'El monto de la devolución supera lo pagado por el cliente.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Monto AS Monto, @Metodo AS Metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_SolicitarCancelacionExcepcional
    @IdReserva INT, @PorcentajePenalizacion DECIMAL(5,2), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @PctPolitica DECIMAL(5,2), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @PorcentajePenalizacion IS NULL OR @PorcentajePenalizacion < 0 OR @PorcentajePenalizacion > 100
        THROW 50273, N'El porcentaje de penalización debe estar entre 0 y 100.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;
    DECLARE @FechaCalculo DATETIME2(0) = CASE WHEN EXISTS (
        SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
        THEN SYSUTCDATETIME() ELSE SYSDATETIME() END;
    SELECT @PctPolitica = PorcentajeAplicado, @Pagado = MontoPagado FROM res.fn_CalculoCancelacion(@IdReserva, @FechaCalculo);
    IF @PorcentajePenalizacion >= @PctPolitica
    BEGIN
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' % de penalización: la excepción debe ser menor. ',
                          N'Para cancelar según la política use la cancelación normal.');
        THROW 50275, @msg, 1;
    END
    SET @Datos = (SELECT @IdReserva AS IdReserva, @PorcentajePenalizacion AS PorcentajePenalizacion,
                         @PctPolitica AS PorcentajePolitica, @Pagado AS MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Cancelar ', @Codigo, ' con ', FORMAT(@PorcentajePenalizacion, '0.##'), ' % de penalización (la política aplica ',
                          FORMAT(@PctPolitica, '0.##'), ' %)');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CANCELACION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER TRIGGER res.trg_Pago_DevolucionCancelacion ON res.Pago AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN res.Cancelacion c ON c.IdReserva = i.IdReserva
        LEFT JOIN res.DevolucionCancelacion d ON d.IdCancelacion = c.IdCancelacion
        WHERE i.TipoMovimiento = 'REEMBOLSO' AND (d.IdDevolucion IS NULL OR d.Estado NOT IN ('PENDIENTE','FALLIDA')
              OR i.Referencia IS NULL OR i.Referencia <> CONCAT('DEV-CANCEL-', d.IdDevolucion)
              OR i.Monto > d.MaximoReembolsable))
        THROW 50309, N'El reembolso no corresponde a una devolución pendiente de cancelación.', 1;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_VersionPolitica_Inmutable ON res.VersionPoliticaCancelacion INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'Las versiones de política no se editan: se registra una nueva versión.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_TramoPoliticaLegado_Inmutable ON res.TramoPoliticaLegado INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'Las condiciones históricas de cancelación son inmutables.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_AceptacionPolitica_Inmutable ON res.AceptacionPoliticaCancelacion INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'La evidencia de aceptación de política es inmutable.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF EXISTS (SELECT 1 FROM #Control014 WHERE Reservas <> (SELECT COUNT_BIG(*) FROM res.Reserva)
    OR Pagos <> (SELECT COUNT_BIG(*) FROM res.Pago) OR Cancelaciones <> (SELECT COUNT_BIG(*) FROM res.Cancelacion)
    OR Habitaciones <> (SELECT COUNT_BIG(*) FROM hab.Habitacion))
    THROW 51405, N'Cambió un conteo de datos que debía conservarse.', 1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_ActivacionPolitica_Definitiva ON res.ActivacionPoliticaCancelacion AFTER UPDATE,DELETE AS
BEGIN
 IF NOT EXISTS(SELECT 1 FROM inserted) OR EXISTS(SELECT 1 FROM deleted WHERE Activa=1)
  THROW 50312,N'La activación de la política es definitiva y su evidencia es inmutable.',1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Reserva_PoliticaActiva ON res.Reserva AFTER INSERT AS
BEGIN
 IF EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WITH(HOLDLOCK) WHERE Id=1 AND Activa=1)
 AND EXISTS(SELECT 1 FROM inserted WHERE ISNULL(VersionPoliticaCancelacion,1)<>2)
  THROW 50310,N'Las nuevas reservaciones requieren aceptación de la política versión 2.',1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ActivarPoliticaCancelacion
 @ShaBackend VARCHAR(40),@ShaFrontend VARCHAR(40),@ConfirmoPublicacionVerificada BIT=0 AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF ISNULL(IS_MEMBER('db_owner'),0)<>1 AND USER_NAME()<>'dbo' THROW 50311,N'La activación requiere administración de la base.',1;
 IF ISNULL(@ConfirmoPublicacionVerificada,0)<>1 OR LEN(ISNULL(@ShaBackend,''))<>40 OR LEN(ISNULL(@ShaFrontend,''))<>40
 OR @ShaBackend COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-fA-F]%' OR @ShaFrontend COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-fA-F]%'
 OR @ShaBackend=REPLICATE('0',40) OR @ShaFrontend=REPLICATE('0',40)
  THROW 50311,N'Confirme la publicación verificada y sus SHA completos antes de activar.',1;
 IF (SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 18)<>6 THROW 50311,N'Complete y verifique primero el esquema 013–018.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  IF EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1 AND Activa=1)
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WHERE Id=1 AND ShaBackend=@ShaBackend AND ShaFrontend=@ShaFrontend)
    THROW 50312,N'La política ya se activó con otra evidencia de publicación.',1;
   COMMIT; RETURN;
  END;
  UPDATE res.ActivacionPoliticaCancelacion SET Activa=1,FechaActivacionUtc=SYSUTCDATETIME(),ShaBackend=@ShaBackend,ShaFrontend=@ShaFrontend,EjecutadaPor=ORIGINAL_LOGIN() WHERE Id=1;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
 DENY INSERT,UPDATE,DELETE ON res.ActivacionPoliticaCancelacion TO rol_api;
 DENY EXECUTE ON res.sp_ActivarPoliticaCancelacion TO rol_api;
END;
INSERT dbo.VersionEsquema(Version, Nombre) VALUES (14, N'Política versionada, aceptación y devoluciones pendientes');
COMMIT TRANSACTION;
PRINT N'014 aplicada.';
GO
SET NOEXEC OFF;
GO
