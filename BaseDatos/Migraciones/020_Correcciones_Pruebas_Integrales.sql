/* 020 — Correcciones de las pruebas integrales del 2026-12-13.
   Requiere 019. sqlcmd -b -I -f 65001; una sola conexión. Transaccional e idempotente (si existe la 20 no hace nada).
   Solo redefine procedimientos/triggers, amplía dos CHECK de tipos de correo (y el de tipos de línea de factura
   en el esquema heredado de producción) y agrega el puesto "Jefe General" en instalaciones nuevas. No modifica reservaciones, pagos, facturas, usuarios ni salarios. Detalle en README_020.md. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 52000,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 52001,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=20) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=19) THROW 52002,N'Aplique primero 019.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 52003,N'Otra actualización está en curso.',1;
-- Tipos de correo nuevos: aviso de no-show y respuesta de Hacienda (simulada)
ALTER TABLE dbo.ColaCorreo DROP CONSTRAINT CK_ColaCorreo_Tipo;
ALTER TABLE dbo.ColaCorreo WITH CHECK ADD CONSTRAINT CK_ColaCorreo_Tipo CHECK (Tipo IN ('RECUPERAR_PASSWORD','ABONO_VENCIDO',
    'FACTURA_ANULADA','FACTURA_EMITIDA','CAMBIO_RESERVA','RESERVA_EXPIRADA','RESERVA_CANCELADA','RESERVA_CONFIRMADA','RESERVA_CREADA',
    'RESERVA_NO_SHOW','FACTURA_HACIENDA'));
ALTER TABLE adm.PreferenciaNotificacion DROP CONSTRAINT CK_PreferenciaNotificacion_Tipo;
ALTER TABLE adm.PreferenciaNotificacion WITH CHECK ADD CONSTRAINT CK_PreferenciaNotificacion_Tipo CHECK (Tipo IN ('ABONO_VENCIDO',
    'CAMBIO_RESERVA','RESERVA_EXPIRADA','RESERVA_CANCELADA','RESERVA_CONFIRMADA','RESERVA_CREADA','RESERVA_NO_SHOW'));
-- Esquema heredado (011 conservó su CHECK anterior): sin CARGO_SERVICIO, el check-out con pedidos no se podía facturar.
-- Solo se amplía la lista; las líneas existentes ya cumplen
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('fac.FacturaDetalle')
               AND name = 'CK_FD_Tipo' AND definition LIKE '%CARGO_SERVICIO%')
BEGIN
    IF OBJECT_ID('fac.CK_FD_Tipo', 'C') IS NOT NULL ALTER TABLE fac.FacturaDetalle DROP CONSTRAINT CK_FD_Tipo;
    ALTER TABLE fac.FacturaDetalle WITH CHECK ADD CONSTRAINT CK_FD_Tipo
        CHECK (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA','SERVICIO_HABITACION','CARGO_SERVICIO','PENALIZACION'));
END
-- El mesero registra pedidos (comida y bebida) desde su tablero: SERVICIO_HABITACION:C
UPDATE rm SET PuedeCrear = 1
FROM seg.RolModulo rm JOIN seg.Rol r ON r.IdRol = rm.IdRol JOIN seg.Modulo m ON m.IdModulo = rm.IdModulo
WHERE r.Codigo = 'MESERO' AND m.Codigo = 'SERVICIO_HABITACION' AND rm.PuedeCrear = 0;
-- Instalaciones nuevas: el README menciona el puesto del Jefe General (sin rol: el rol JEFE solo lo da el aprovisionamiento)
-- Una base con Jefe ya aprovisionado (producción) conserva sus puestos tal cual
IF NOT EXISTS (SELECT 1 FROM rh.Puesto WHERE Nombre = 'Jefe General')
   AND NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE r.Codigo = 'JEFE')
    INSERT rh.Puesto(Nombre, IdRol, Activo) VALUES ('Jefe General', NULL, 1);
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: devuelve la versión pedida si está registrada; si no, la mayor anterior. Azure (1..N seguidas) responde igual que antes
CREATE OR ALTER PROCEDURE res.sp_VerificarEsquemaAplicacion @VersionRequerida INT
WITH EXECUTE AS OWNER
AS
BEGIN
 SET NOCOUNT ON;
 IF @VersionRequerida IS NULL OR @VersionRequerida<11 OR @VersionRequerida>999999
  THROW 51820,N'Contrato de esquema inválido.',1;
 SELECT IIF(EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=@VersionRequerida),@VersionRequerida,
            ISNULL((SELECT MAX(Version) FROM dbo.VersionEsquema WHERE Version<@VersionRequerida),0)) AS [Value];
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: montos de los correos como en la API (₡92 654,00)
CREATE OR ALTER FUNCTION dbo.fn_Colones(@Monto DECIMAL(14,2)) RETURNS NVARCHAR(40)
AS
BEGIN
    RETURN CONCAT(N'₡', FORMAT(@Monto, N'N2', N'es-CR'));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT=1;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    -- 020: un tipo inexistente o sin capacidad no es "hotel lleno"
    IF EXISTS (SELECT 1 FROM @Items i WHERE i.IdHabitacion IS NULL AND i.IdTipoHabitacion IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion t WHERE t.IdTipoHabitacion = i.IdTipoHabitacion AND t.Activo = 1))
        THROW 50024, N'El tipo de habitación no existe o no está disponible.', 1;
    IF EXISTS (SELECT 1 FROM @Items i
               LEFT JOIN hab.Habitacion h ON h.IdHabitacion = i.IdHabitacion
               WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion t
                                 WHERE t.Activo = 1 AND t.CapacidadMaxima >= i.Adultos + i.Ninos
                                   AND (COALESCE(h.IdTipoHabitacion, i.IdTipoHabitacion) IS NULL
                                        OR t.IdTipoHabitacion = COALESCE(h.IdTipoHabitacion, i.IdTipoHabitacion))))
        THROW 50025, N'La cantidad de personas supera la capacidad máxima de ese tipo de habitación.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        -- La 015 conserva la transición de la nueva 014. Una 014 antigua sin control sigue estricta.
        -- 020: sin OBJECT_ID (rol_api no ve la tabla y la política quedaba siempre obligatoria)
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
        DECLARE @PerfilPropio BIT = IIF(@Canal='RECEPCION',0,1);
        EXEC fac.sp_GuardarPreferenciaReserva @IdReserva=@IdReserva, @Modalidad=@ModalidadComprobante,
            @IdPerfilFiscal=@IdPerfilFiscal, @IdUsuario=@IdUsuario, @Propio=@PerfilPropio, @Crear=1;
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
                -- 020: si pidió un tipo, se nombra el tipo agotado (puede haber otros libres)
                IF @IdHab IS NULL AND @IdTipo IS NOT NULL
                BEGIN
                    DECLARE @MsgTipo NVARCHAR(300) = CONCAT(N'No quedan habitaciones de tipo ',
                        (SELECT Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipo),
                        N' para esas fechas y cantidad de personas.');
                    THROW 50010, @MsgTipo, 1;
                END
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
                      N' fue registrada. Total: ', dbo.fn_Colones(r.Total), N'. Anticipo requerido: ', dbo.fn_Colones(r.AnticipoRequerido),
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
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: medio de pago de Hacienda (el método con el que más se pagó), igual que RepositorioFacturacion
CREATE OR ALTER PROCEDURE fac.sp_AsignarMedioPago @IdFactura INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE f SET MedioPago = m.Codigo
    FROM fac.Factura f
    CROSS APPLY (SELECT TOP (1) CASE p.Metodo WHEN 'EFECTIVO' THEN '01' WHEN 'TARJETA' THEN '02'
                                              WHEN 'TRANSFERENCIA' THEN '04' WHEN 'SINPE' THEN '06' END AS Codigo
                 FROM res.Pago p WHERE p.IdReserva = f.IdReserva AND p.Anulado = 0 AND p.TipoMovimiento <> 'REEMBOLSO'
                 GROUP BY p.Metodo ORDER BY SUM(p.Monto) DESC, p.Metodo) m
    WHERE f.IdFactura = @IdFactura AND f.MedioPago IS NULL AND f.EstadoHacienda = 'PENDIENTE' AND m.Codigo IS NOT NULL;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Factura de la estadía con detalle para Hacienda:
   - Hospedaje: una línea por habitación y tramo de tarifa (temporada alta, baja o regular)
   - Servicio a la habitación: una línea por producto (13% IVA) + una línea de cargo por servicio (sin IVA)
   - El descuento de la reservación se aplica POR LÍNEA según a qué aplica; si es un monto fijo se prorratea */
CREATE OR ALTER PROCEDURE fac.sp_GenerarFacturaEstadia @IdReserva INT, @IdUsuario INT = NULL, @IdFactura INT OUTPUT, @DesdeCheckOut BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    DECLARE @L fac.tp_LineaFactura;
    DECLARE @Eleg TABLE (Orden INT PRIMARY KEY, Bruto DECIMAL(12,2));
    DECLARE @IVA DECIMAL(5,2) = dbo.fn_Param('PCT_IVA'), @PctServ DECIMAL(5,2) = dbo.fn_Param('PCT_SERVICIO'),
            @IdDesc INT, @TipoDesc VARCHAR(10), @ValorDesc DECIMAL(12,2), @AplicaA VARCHAR(19), @NomDesc VARCHAR(80),
            @Base DECIMAL(12,2), @Fijo DECIMAL(12,2);
    BEGIN TRY
        IF @tc = 0 BEGIN TRAN;
        -- 020: una estadía en curso solo se factura dentro del check-out (si no, el check-out queda bloqueado)
        IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva
                       AND (Estado = 'CHECKOUT' OR (Estado = 'CHECKIN' AND @DesdeCheckOut = 1)))
            THROW 50060, N'La estadía se factura al hacer el check-out.', 1;
        IF EXISTS (SELECT 1 FROM fac.Factura WHERE IdReserva = @IdReserva AND Estado <> 'ANULADA' AND TipoDocumento <> 'NC')
            THROW 50061, N'La reservación ya tiene un comprobante vigente. Anúlelo antes de emitir otro.', 1;

        -- Hospedaje y personas extra: tramos continuos de noches con el mismo precio pactado
        WITH n AS (
            SELECT lin.IdReservaHabitacion, h.Codigo, t.CodigoCabys, lin.PersonasExtra,
                   x.Fecha, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra,
                   DATEDIFF(DAY, '20000101', x.Fecha)
                   - ROW_NUMBER() OVER (PARTITION BY lin.IdReservaHabitacion, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra
                                        ORDER BY x.Fecha) AS Tramo
            FROM res.ReservaHabitacion lin
            JOIN hab.Habitacion h     ON h.IdHabitacion = lin.IdHabitacion
            JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            JOIN res.ReservaHabitacionNoche x ON x.IdReservaHabitacion = lin.IdReservaHabitacion
                                             AND x.Fecha >= lin.FechaDesde AND x.Fecha < lin.FechaHasta
            WHERE lin.IdReserva = @IdReserva AND lin.Estado <> 'CANCELADA'
        ), g AS (
            SELECT IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra,
                   MIN(Fecha) AS Desde, DATEADD(DAY, 1, MAX(Fecha)) AS Hasta, COUNT(*) AS Noches
            FROM n
            GROUP BY IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra, Tramo
        )
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdReservaHabitacion)
        SELECT z.TipoLinea, z.CodigoCabys, z.Descripcion, z.Cantidad, z.PrecioUnitario, @IVA, z.IdReservaHabitacion
        FROM (SELECT 1 AS Ord, g.IdReservaHabitacion, g.Desde, 'HOSPEDAJE' AS TipoLinea, g.CodigoCabys,
                     CONCAT('Hospedaje hab. ', g.Codigo, ISNULL(' - ' + tm.Nombre, ''), ' (', CONVERT(CHAR(10), g.Desde, 103),
                            ' - ', CONVERT(CHAR(10), g.Hasta, 103), ')') AS Descripcion,
                     CAST(g.Noches AS DECIMAL(10,2)) AS Cantidad, g.PrecioNoche AS PrecioUnitario
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              UNION ALL
              SELECT 2, g.IdReservaHabitacion, g.Desde, 'PERSONA_EXTRA', g.CodigoCabys,
                     CONCAT('Persona(s) extra hab. ', g.Codigo, ': ', g.PersonasExtra, ' x ', g.Noches, ' noche(s)',
                            ISNULL(' - ' + tm.Nombre, '')),
                     CAST(g.Noches * g.PersonasExtra AS DECIMAL(10,2)), g.PrecioPersonaExtra
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              WHERE g.PersonasExtra > 0 AND g.PrecioPersonaExtra > 0) z
        ORDER BY z.IdReservaHabitacion, z.Desde, z.Ord;

        -- Servicio a la habitación
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdPedido)
        SELECT s.TipoLinea, s.CodigoCabys, s.Descripcion, s.Cantidad, s.PrecioUnitario, s.PctImp, s.IdPedido
        FROM (SELECT p.IdPedido, 1 AS Ord, pd.IdPedidoDetalle AS Sub, 'SERVICIO_HABITACION' AS TipoLinea, pm.CodigoCabys,
                     LEFT(CONCAT('Pedido #', p.IdPedido, ': ', CAST(pm.Nombre AS VARCHAR(80))), 200) AS Descripcion,
                     CAST(pd.Cantidad AS DECIMAL(10,2)) AS Cantidad, pd.PrecioUnitario, @IVA AS PctImp
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              JOIN coc.PedidoDetalle pd ON pd.IdPedido = p.IdPedido
              JOIN coc.ProductoMenu pm  ON pm.IdProducto = pd.IdProducto
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0
              UNION ALL
              SELECT p.IdPedido, 2, 0, 'CARGO_SERVICIO', NULL,
                     CONCAT('Cargo por servicio ', @PctServ, '% - pedido #', p.IdPedido), 1, p.CargoServicio, 0
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0 AND p.CargoServicio > 0) s
        ORDER BY s.IdPedido, s.Ord, s.Sub;

        -- Descuento por línea
        SELECT @IdDesc = d.IdDescuento, @TipoDesc = d.Tipo, @ValorDesc = d.Valor, @AplicaA = d.AplicaA, @NomDesc = d.Nombre
        FROM res.Reserva r JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
        IF @IdDesc IS NOT NULL
        BEGIN
            INSERT @Eleg(Orden, Bruto)
            SELECT Orden, CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) FROM @L
            WHERE CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) > 0
              AND (   (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA') AND @AplicaA IN ('HOSPEDAJE','TODO'))
                   OR (TipoLinea = 'SERVICIO_HABITACION'         AND @AplicaA IN ('SERVICIO_HABITACION','TODO')));
            IF @TipoDesc = 'PORCENTAJE'
                UPDATE l SET IdDescuento = @IdDesc, PorcentajeDescuento = @ValorDesc,
                             MontoDescuento = ROUND(e.Bruto * @ValorDesc / 100, 2), NaturalezaDescuento = @NomDesc
                FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
            ELSE
            BEGIN
                SELECT @Base = ISNULL(SUM(Bruto), 0) FROM @Eleg;
                SET @Fijo = IIF(@ValorDesc > @Base, @Base, @ValorDesc);
                IF @Base > 0
                BEGIN
                    UPDATE l SET IdDescuento = @IdDesc, MontoDescuento = ROUND(@Fijo * e.Bruto / @Base, 2), NaturalezaDescuento = @NomDesc
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                    -- el residuo del redondeo va a la línea más grande
                    UPDATE @L SET MontoDescuento = MontoDescuento + (@Fijo - (SELECT SUM(MontoDescuento) FROM @L))
                    WHERE Orden = (SELECT TOP (1) Orden FROM @Eleg ORDER BY Bruto DESC, Orden);
                    UPDATE l SET PorcentajeDescuento = ROUND(l.MontoDescuento * 100 / e.Bruto, 2)
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                END
            END
        END

        EXEC fac.sp_EmitirComprobante @IdReserva, 'ESTADIA', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
        UPDATE coc.Pedido SET Facturado = 1 WHERE IdPedido IN (SELECT IdPedido FROM @L WHERE IdPedido IS NOT NULL);
        UPDATE f SET Estado = 'PAGADA' FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva
        WHERE f.IdFactura = @IdFactura AND r.MontoPagado >= f.Total;
        EXEC fac.sp_AsignarMedioPago @IdFactura;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT f.ReceptorCorreo,
               -- 020: la factura normal no se anuncia como electrónica ni lleva clave
               IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', CONCAT(N'Factura ', f.NumeroFactura),
                   CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', N'Tiquete electrónico '), f.Consecutivo)),
               CONCAT(N'Gracias por su estadía. Total facturado: ', dbo.fn_Colones(f.Total),
                      IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', N'', CONCAT(N'. Clave: ', f.Clave)), N'.'),
               'FACTURA_EMITIDA', f.IdFactura
        FROM fac.Factura f LEFT JOIN fac.DatosComprobante dc ON dc.IdFactura = f.IdFactura WHERE f.IdFactura = @IdFactura;
        IF @tc = 0 COMMIT;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckOut @IdReserva INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Salida DATE,@Corte DATE,@Cliente INT,@Factura INT,@Hoy DATE=CONVERT(DATE,dbo.fn_AhoraCostaRica());
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Salida=FechaSalida,@Cliente=IdCliente FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado='CHECKOUT' SELECT @Factura=IdFactura FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='CHECKOUT';
  IF @Factura IS NULL
  BEGIN
   IF @Estado IS NULL OR @Estado<>'CHECKIN' THROW 50050,N'Solo se hace check-out de una reservación con check-in.',1;
   IF EXISTS(SELECT 1 FROM coc.Pedido p JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=p.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND p.Estado NOT IN('ENTREGADO','CANCELADO'))
    THROW 50051,N'Hay pedidos de servicio a la habitación sin entregar.',1;
   -- 020: una salida anticipada no recorta la estadía: se cobran todas las noches reservadas
   UPDATE res.ReservaHabitacion SET Estado='FINALIZADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
   EXEC res.sp_RecalcularReserva @IdReserva;
   EXEC fac.sp_GenerarFacturaEstadia @IdReserva,@IdUsuario,@Factura OUTPUT,@DesdeCheckOut=1;
   UPDATE res.Reserva SET Estado='CHECKOUT',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
   UPDATE h SET Estado='LIMPIEZA' FROM hab.Habitacion h WHERE h.Estado='OCUPADA'
   AND EXISTS(SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdReserva=@IdReserva AND l.IdHabitacion=h.IdHabitacion AND l.Estado='FINALIZADA');
   UPDATE t SET Estado='EXPIRADA',FechaRevocacion=SYSDATETIME() FROM hab.TarjetaHabitacion t JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=t.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND t.Estado='ACTIVA';
   UPDATE res.Cliente SET EstadiasCompletadas=EstadiasCompletadas+1,EsFrecuente=IIF(EstadiasCompletadas+1>=dbo.fn_Param('ESTADIAS_CLIENTE_FRECUENTE'),1,EsFrecuente) WHERE IdCliente=@Cliente;
   INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,IdFactura) VALUES(@IdReserva,'CHECKOUT',@IdUsuario,@Factura);
  END;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 SELECT f.IdFactura,f.TipoDocumento,f.Consecutivo,f.Clave,f.Subtotal,f.Descuento,f.Impuesto,f.Total,f.Estado,r.MontoPagado,
 IIF(f.Total>r.MontoPagado,f.Total-r.MontoPagado,0) SaldoPorCobrar,IIF(r.MontoPagado>f.Total,r.MontoPagado-f.Total,0) SaldoAFavorCliente
 FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva=f.IdReserva WHERE f.IdFactura=@Factura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Llega un huésped con vehículo: se asigna un espacio libre. La fecha y hora de entrada las pone la BD
CREATE OR ALTER PROCEDURE hab.sp_RegistrarEntradaParqueo
    @IdEspacio INT, @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12),
    @Observaciones VARCHAR(300) = NULL, @IdUsuario INT, @IdEstancia INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @EstadoReserva VARCHAR(12);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF adm.fn_ServicioAbierto('PARQUEO') = 0
        THROW 50210, N'El parqueo está fuera de su horario de funcionamiento.', 1;
    SELECT @EstadoReserva = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @EstadoReserva IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @EstadoReserva NOT IN ('CONFIRMADA','CHECKIN')
        THROW 50211, N'El parqueo es para huéspedes con una reservación confirmada o en estadía.', 1;
    -- 020: una reservación futura todavía no usa el parqueo
    IF @EstadoReserva = 'CONFIRMADA' AND EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva
                                                 AND FechaEntrada > CONVERT(DATE, dbo.fn_AhoraCostaRica()))
        THROW 50215, N'El vehículo puede ingresar a partir del día de llegada de la reservación.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA'
            THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'Ese vehículo ya está registrado dentro del parqueo.', 1;
        INSERT hab.EstanciaParqueo(IdEspacio, IdReserva, Placa, TipoVehiculo, Observaciones, RegistradoPor)
        VALUES (@IdEspacio, @IdReserva, @Placa, @TipoVehiculo, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
        SET @IdEstancia = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_AsignarTecnicoMantenimiento @IdSolicitud INT, @IdTecnico INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    -- 020: mismo criterio que hab.sp_ListarTecnicosMantenimiento
    IF NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                   WHERE ur.IdUsuario = @IdTecnico AND r.Codigo = 'MANTENIMIENTO' AND r.Activo = 1)
        THROW 50237, N'El empleado indicado no es técnico de mantenimiento.', 1;
    UPDATE hab.SolicitudMantenimiento SET IdTecnico = @IdTecnico
    WHERE IdSolicitud = @IdSolicitud AND Estado IN ('PENDIENTE','EN_PROCESO');
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud ya está cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Penalización ya cobrada con lo pagado (cancelación o no-show): se emite y queda PAGADA
CREATE OR ALTER PROCEDURE fac.sp_FacturarPenalizacion @IdReserva INT, @Monto DECIMAL(12,2), @Descripcion VARCHAR(200),
                                             @IdUsuario INT, @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @L fac.tp_LineaFactura;
    INSERT @L(TipoLinea, Descripcion, Cantidad, PrecioUnitario) VALUES ('PENALIZACION', @Descripcion, 1, @Monto);
    EXEC fac.sp_EmitirComprobante @IdReserva, 'PENALIZACION', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
    UPDATE fac.Factura SET Estado = 'PAGADA' WHERE IdFactura = @IdFactura AND Estado = 'EMITIDA';
    EXEC fac.sp_AsignarMedioPago @IdFactura;
    -- 020: el cliente recibe también el comprobante de la penalización
    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT f.ReceptorCorreo,
           IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', CONCAT(N'Factura ', f.NumeroFactura),
               CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', N'Tiquete electrónico '), f.Consecutivo)),
           CONCAT(N'Se emitió el comprobante de la penalización de la reserva ', r.CodigoReserva, N' por ', dbo.fn_Colones(f.Total),
                  N', cubierto con lo que ya había pagado.', IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', N'', CONCAT(N' Clave: ', f.Clave, N'.'))),
           'FACTURA_EMITIDA', f.IdFactura
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva
    LEFT JOIN fac.DatosComprobante dc ON dc.IdFactura = f.IdFactura
    WHERE f.IdFactura = @IdFactura;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_RegistrarNoShow @IdReserva INT,@IdUsuario INT,@Motivo NVARCHAR(500),@MontoPagadoEsperado DECIMAL(12,2)=NULL,@PorcentajeEsperado DECIMAL(5,2)=NULL AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','A';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 IF ISNULL(LEN(LTRIM(RTRIM(@Motivo))),0)<10 THROW 50421,N'Indique el motivo y la comprobación de la ausencia (al menos 10 caracteres).',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Neto DECIMAL(12,2),@Pct DECIMAL(5,2)=dbo.fn_Param('PCT_PENALIZACION_NO_SHOW'),@Retenido DECIMAL(12,2),@Factura INT,@Desc VARCHAR(200);
 IF @Pct IS NULL OR @Pct NOT BETWEEN 0 AND 100 THROW 50421,N'El porcentaje de no-show configurado es inválido.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Neto=MontoPagado FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado IS NULL THROW 50030,N'La reservación no existe.',1;
  IF @Estado='NO_SHOW' AND EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW')
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW' AND IdUsuario=@IdUsuario AND Motivo=LTRIM(RTRIM(@Motivo)))
    THROW 50423,N'La ausencia ya fue confirmada. Se conserva su motivo y responsable original.',1;
   COMMIT; RETURN;
  END;
  IF @Estado<>'CONFIRMADA' THROW 50422,N'Solo se registra ausencia de una reserva confirmada sin check-in.',1;
  IF CONVERT(DATE,dbo.fn_AhoraCostaRica())<=@Entrada THROW 50422,N'La ausencia solo puede confirmarse a partir del día siguiente a la llegada prevista, en horario de Costa Rica.',1;
  IF @MontoPagadoEsperado IS NULL OR @PorcentajeEsperado IS NULL OR @MontoPagadoEsperado<>@Neto OR @PorcentajeEsperado<>@Pct
   THROW 50425,N'Cambiaron los pagos o la retención desde la revisión. Actualice el resumen antes de confirmar la ausencia.',1;
  SET @Neto=IIF(@Neto>0,@Neto,0); SET @Retenido=ROUND(@Neto*@Pct/100,2);
  UPDATE res.ReservaHabitacion SET Estado='CANCELADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
  UPDATE res.Abono SET Estado='ANULADO' WHERE IdReserva=@IdReserva AND Estado IN('PENDIENTE','VENCIDO');
  UPDATE res.Reserva SET Estado='NO_SHOW',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
  IF @Retenido>0
  BEGIN
   SET @Desc=CONCAT('Penalización por no presentarse (',@Pct,'% de lo pagado neto)');
   EXEC fac.sp_FacturarPenalizacion @IdReserva,@Retenido,@Desc,@IdUsuario,@Factura OUTPUT;
  END;
  INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,Motivo,IdFactura,PorcentajeRetencion,MontoRecibido,MontoRetenido,MaximoReembolsable)
   VALUES(@IdReserva,'NO_SHOW',@IdUsuario,LTRIM(RTRIM(@Motivo)),@Factura,@Pct,@Neto,@Retenido,@Neto-@Retenido);
  -- 020: aviso al cliente (tipo desactivable en Configuración)
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
  SELECT pe.Correo,CONCAT(N'Reserva ',r.CodigoReserva,N' no presentada'),
   CONCAT(N'Registramos que no se presentó a su reserva del ',CONVERT(CHAR(10),r.FechaEntrada,103),N'. Las habitaciones fueron liberadas.',
          IIF(@Retenido>0,CONCAT(N' Se retuvo ',dbo.fn_Colones(@Retenido),N' de lo pagado como penalización.'),N'')),
   'RESERVA_NO_SHOW',r.IdReserva
  FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente WHERE r.IdReserva=@IdReserva;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Recuperación de contraseña y comprobantes electrónicos no se pueden desactivar (el CHECK lo impide)
CREATE OR ALTER PROCEDURE adm.sp_GuardarPreferenciaNotificacion @Tipo VARCHAR(30), @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @Tipo NOT IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO','RESERVA_NO_SHOW')
        THROW 50286, N'Ese tipo de correo no se puede desactivar (seguridad o comprobantes electrónicos).', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.PreferenciaNotificacion WITH (UPDLOCK, HOLDLOCK)
        SET Activa = @Activa, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario WHERE Tipo = @Tipo;
        IF @@ROWCOUNT = 0
            INSERT adm.PreferenciaNotificacion(Tipo, Activa, ModificadoPor) VALUES (@Tipo, @Activa, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarPreferenciasNotificacion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT t.Tipo, t.Descripcion, CAST(ISNULL(p.Activa, 1) AS BIT) AS Activa, p.FechaModificacion
    FROM (VALUES ('RESERVA_CREADA', 'Reservación registrada'), ('RESERVA_CONFIRMADA', 'Anticipo recibido / reservación confirmada'),
                 ('RESERVA_CANCELADA', 'Reservación cancelada'), ('RESERVA_EXPIRADA', 'Reservación expirada sin anticipo'),
                 ('CAMBIO_RESERVA', 'Cambios en la reservación'), ('ABONO_VENCIDO', 'Abono vencido'), ('RESERVA_NO_SHOW', 'Reservación no presentada')) t(Tipo, Descripcion)
    LEFT JOIN adm.PreferenciaNotificacion p ON p.Tipo = t.Tipo
    ORDER BY t.Tipo;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_CancelarPedido @IdPedido INT, @Motivo VARCHAR(200), @IdClienteSolicitante INT = NULL, @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'A';
    DECLARE @Estado VARCHAR(15), @IdCliente INT;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = p.Estado, @IdCliente = r.IdCliente
        FROM coc.Pedido p WITH (UPDLOCK, HOLDLOCK)
        JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        WHERE p.IdPedido = @IdPedido;
        IF @Estado IS NULL THROW 50081, N'El pedido no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        -- 020: el mensaje dice en qué etapa está
        IF @Estado = 'ENTREGADO' THROW 50084, N'El pedido ya fue entregado: no se puede cancelar.', 1;
        IF @Estado = 'CANCELADO' THROW 50085, N'El pedido ya estaba cancelado.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADO')
            THROW 50083, N'El pedido ya está en preparación: la cancelación está bloqueada.', 1;
        UPDATE coc.Pedido SET Estado = 'CANCELADO', FechaCancelado = SYSDATETIME(), MotivoCancelacion = @Motivo
        WHERE IdPedido = @IdPedido;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_CambiarEstadoPedido @IdPedido INT,@EstadoNuevo VARCHAR(15),@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @EstadoNuevo='CANCELADO' THROW 50080,N'Para cancelar use coc.sp_CancelarPedido.',1;
 DECLARE @Modulo VARCHAR(30)=IIF(@EstadoNuevo IN('EN_CAMINO','ENTREGADO'),'SERVICIO_HABITACION','COCINA'),
 @Actual VARCHAR(15),@Cocina INT,@Entrega INT,
 @Esperado VARCHAR(15)=CASE @EstadoNuevo WHEN 'CONFIRMADO' THEN 'PENDIENTE' WHEN 'EN_PREPARACION' THEN 'CONFIRMADO'
 WHEN 'EMPAQUETADO' THEN 'EN_PREPARACION' WHEN 'EN_CAMINO' THEN 'EMPAQUETADO' WHEN 'ENTREGADO' THEN 'EN_CAMINO' END;
 EXEC seg.sp_ExigirPermiso @IdUsuario,@Modulo,'E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Esta operación requiere un empleado activo.',1;
 IF @Esperado IS NULL THROW 50076,N'Etapa de pedido inválida.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  SELECT @Actual=Estado,@Cocina=IdUsuarioCocina,@Entrega=IdUsuarioEntrega FROM coc.Pedido WITH(UPDLOCK,HOLDLOCK) WHERE IdPedido=@IdPedido;
  IF @Actual IS NULL THROW 50081,N'El pedido no existe.',1;
  -- Solo el mismo responsable puede repetir la misma solicitud sin cambiar asignación ni emitir otro evento.
  IF @Actual=@EstadoNuevo AND IIF(@Modulo='COCINA',@Cocina,@Entrega)=@IdUsuario
  BEGIN
   COMMIT; SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido=@IdPedido; RETURN;
  END;
  -- 020: si el pedido está antes de la etapa esperada, el usuario quiso saltarse una
  IF @Actual<>@Esperado AND CHARINDEX(','+@Actual+',',',PENDIENTE,CONFIRMADO,EN_PREPARACION,EMPAQUETADO,EN_CAMINO,')
                            < CHARINDEX(','+@Esperado+',',',PENDIENTE,CONFIRMADO,EN_PREPARACION,EMPAQUETADO,EN_CAMINO,')
  BEGIN
   DECLARE @msg NVARCHAR(300)=CONCAT(N'El pedido está en ',REPLACE(@Actual,'_',' '),N': antes debe pasar a ',REPLACE(@Esperado,'_',' '),N'.');
   THROW 50411,@msg,1;
  END;
  IF @Actual<>@Esperado THROW 50410,N'Otro empleado ya atendió el pedido o cambió su etapa. Actualice el tablero.',1;
  UPDATE coc.Pedido SET Estado=@EstadoNuevo,
   FechaConfirmado=IIF(@EstadoNuevo='CONFIRMADO',SYSDATETIME(),FechaConfirmado),
   FechaPreparacion=IIF(@EstadoNuevo='EN_PREPARACION',SYSDATETIME(),FechaPreparacion),
   FechaEmpaquetado=IIF(@EstadoNuevo='EMPAQUETADO',SYSDATETIME(),FechaEmpaquetado),
   FechaEnCamino=IIF(@EstadoNuevo='EN_CAMINO',SYSDATETIME(),FechaEnCamino),
   FechaEntregado=IIF(@EstadoNuevo='ENTREGADO',SYSDATETIME(),FechaEntregado),
   IdUsuarioCocina=CASE WHEN @EstadoNuevo='CONFIRMADO' THEN @IdUsuario WHEN @Modulo='COCINA' THEN COALESCE(IdUsuarioCocina,@IdUsuario) ELSE IdUsuarioCocina END,
   IdUsuarioEntrega=CASE WHEN @EstadoNuevo='EN_CAMINO' THEN @IdUsuario ELSE IdUsuarioEntrega END
  WHERE IdPedido=@IdPedido;
  IF @EstadoNuevo='CONFIRMADO' INSERT coc.AceptacionPedido(IdPedido,IdUsuario) VALUES(@IdPedido,@IdUsuario);
  COMMIT;
  SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido=@IdPedido;
 END TRY
 BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Bebida lista. Si el pedido es solo de bar y ya no quedan bebidas por preparar, pasa a EMPAQUETADO
-- (listo para que el mesero lo lleve, igual que un pedido de cocina)
CREATE OR ALTER PROCEDURE coc.sp_MarcarListoBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT, @EstadoLinea VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        SELECT @EstadoLinea = Estado FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @EstadoLinea = 'LISTO' THROW 50253, N'Esa bebida ya está lista.', 1;
        -- 020: sin inicio no hay tiempo de preparación
        IF @EstadoLinea IS NULL THROW 50255, N'Inicie la preparación de la bebida antes de marcarla lista.', 1;
        UPDATE coc.PreparacionBar SET Estado = 'LISTO', FechaListo = SYSDATETIME() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 AND NOT EXISTS (SELECT 1 FROM coc.PedidoDetalle d
                                        LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle
                                        WHERE d.IdPedido = @IdPedido AND ISNULL(b.Estado, '') <> 'LISTO')
            EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EMPAQUETADO', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Las horas de un periodo ya aprobado o pagado no cambian: cambiarlas descuadraría lo que se pagó
CREATE OR ALTER TRIGGER rh.trg_RegistroHoras_Control ON rh.RegistroHoras AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50133, N'Un registro de horas no cambia de empleado: regístrelo de nuevo.', 1;
    -- 020: solo días ya trabajados (hora de Costa Rica)
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.IdRegistro = i.IdRegistro
               WHERE (d.IdRegistro IS NULL OR i.Fecha <> d.Fecha OR i.HorasOrdinarias <> d.HorasOrdinarias OR i.HorasExtra <> d.HorasExtra)
                 AND i.Fecha > CONVERT(DATE, dbo.fn_AhoraCostaRica()))
        THROW 50134, N'No se registran horas de días que todavía no han pasado.', 1;
    IF EXISTS (SELECT 1 FROM (SELECT Fecha FROM inserted UNION SELECT Fecha FROM deleted) x
               JOIN rh.Planilla p ON x.Fecha BETWEEN p.FechaInicio AND p.FechaFin
               WHERE p.Estado IN ('APROBADA','PAGADA'))
        THROW 50131, N'Ese día ya pertenece a una planilla aprobada o pagada: sus horas no se modifican.', 1;
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'rh.RegistroHoras', IIF(d.IdRegistro IS NULL, 'INSERT', 'UPDATE'), i.IdRegistro,
           CASE WHEN d.IdRegistro IS NOT NULL THEN (SELECT d.Fecha, d.HorasOrdinarias, d.HorasExtra, d.Aprobado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.IdEmpleado, i.Fecha, i.HorasOrdinarias, i.HorasExtra, i.Aprobado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdRegistro = i.IdRegistro;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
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
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' %% de penalización: la excepción debe ser menor. ',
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
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Pago_Procesar ON res.Pago AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(Monto) OR UPDATE(IdReserva) OR UPDATE(TipoMovimiento) OR UPDATE(Metodo))
        THROW 50090, N'Un pago no se modifica: se anula y se registra uno nuevo.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPago = i.IdPago WHERE d.Anulado = 1 AND i.Anulado = 0)
        THROW 50091, N'Un pago anulado no puede reactivarse.', 1;
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento <> 'REEMBOLSO' AND r.Estado IN ('CANCELADA','EXPIRADA','NO_SHOW'))
        THROW 50092, N'No se reciben pagos en una reservación cancelada, expirada o no presentada.', 1;

    DECLARE @Res TABLE (IdReserva INT PRIMARY KEY);
    INSERT @Res SELECT DISTINCT IdReserva FROM inserted;

    IF EXISTS (SELECT 1 FROM @Res x
               CROSS APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                            FROM res.Pago p WHERE p.IdReserva = x.IdReserva AND p.Anulado = 0) s
               WHERE s.Neto < 0)
        THROW 50093, N'El reembolso supera el monto pagado.', 1;

    UPDATE r SET MontoPagado = ISNULL(s.Neto, 0)
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    OUTER APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                 FROM res.Pago p WHERE p.IdReserva = r.IdReserva AND p.Anulado = 0) s;

    -- Abono mínimo (PCT_ABONO_MINIMO del total), salvo que el pago cancele el saldo
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento = 'ABONO' AND r.MontoPagado < r.Total
                 AND i.Monto < ROUND(r.Total * dbo.fn_Param('PCT_ABONO_MINIMO') / 100, 2))
        THROW 50160, N'El abono es menor al mínimo permitido (parámetro PCT_ABONO_MINIMO) y no cancela el saldo.', 1;

    -- Lo pagado se aplica a las cuotas del plan de abonos en orden
    UPDATE a SET MontoPagado = d.Pagado,
                 Estado    = CASE WHEN d.Pagado >= a.MontoProgramado THEN 'PAGADO'
                                  WHEN a.FechaLimite < SYSDATETIME() THEN 'VENCIDO' ELSE 'PENDIENTE' END,
                 FechaPago = CASE WHEN d.Pagado >= a.MontoProgramado THEN ISNULL(a.FechaPago, SYSDATETIME()) END
    FROM @Res x
    JOIN res.Reserva r ON r.IdReserva = x.IdReserva AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT')
    CROSS APPLY res.fn_DistribucionAbonos(x.IdReserva) d
    JOIN res.Abono a ON a.IdAbono = d.IdAbono;

    -- Anticipo cubierto -> CONFIRMADA (la habitación deja de expirar)
    DECLARE @Conf TABLE (IdReserva INT);
    UPDATE r SET Estado = 'CONFIRMADA', FechaExpiracion = NULL, FechaModificacion = SYSDATETIME()
    OUTPUT inserted.IdReserva INTO @Conf
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE r.Estado = 'PENDIENTE' AND r.MontoPagado >= r.AnticipoRequerido;

    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' confirmada'),
           CONCAT(N'Recibimos su anticipo. Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ',
                  CONVERT(CHAR(10), r.FechaSalida, 103), N' está confirmada. Saldo pendiente: ', dbo.fn_Colones(r.SaldoTotal), N'.'),
           'RESERVA_CONFIRMADA', r.IdReserva
    FROM @Conf k JOIN res.Reserva r ON r.IdReserva = k.IdReserva JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente;

    -- Comprobante cubierto -> PAGADA (las notas de crédito no se pagan)
    UPDATE f SET Estado = 'PAGADA'
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE f.Estado = 'EMITIDA' AND f.TipoDocumento <> 'NC' AND r.MontoPagado >= f.Total;

    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'res.Pago', IIF(d.IdPago IS NULL, 'INSERT', 'UPDATE'), i.IdPago,
           CASE WHEN d.IdPago IS NOT NULL THEN (SELECT d.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.IdReserva, i.TipoMovimiento, i.Metodo, i.Monto, i.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdPago = i.IdPago;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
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
                      N'Monto pagado: ', dbo.fn_Colones(k.MontoPagado), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      dbo.fn_Colones(k.MontoRetenido), N'). Devolución pendiente de registro interno: ', dbo.fn_Colones(k.MontoReembolso), N'.',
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
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Cambio de habitación (antes o durante la estadía). Sin @IdHabitacionNueva se asigna automáticamente
CREATE OR ALTER PROCEDURE res.sp_CambiarHabitacion
    @IdReservaHabitacion INT, @IdHabitacionNueva INT = NULL, @Adultos TINYINT = NULL, @Ninos TINYINT = NULL,
    @Motivo VARCHAR(200), @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @EstadoRes VARCHAR(12), @Desde DATE, @Hasta DATE, @IdHabAnt INT, @IdTipoAnt INT,
            @Ad INT, @Ni INT, @Efectiva DATE, @Hoy DATE = CAST(SYSDATETIME() AS DATE), @TotalAntes DECIMAL(12,2), @Nueva INT;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        SELECT @IdReserva = lin.IdReserva, @EstadoRes = r.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta,
               @IdHabAnt = lin.IdHabitacion, @IdTipoAnt = h.IdTipoHabitacion,
               @Ad = ISNULL(@Adultos, lin.Adultos), @Ni = ISNULL(@Ninos, lin.Ninos), @TotalAntes = r.Total
        FROM res.ReservaHabitacion lin
        JOIN res.Reserva r    ON r.IdReserva = lin.IdReserva
        JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion AND lin.Estado = 'ACTIVA';
        IF @IdReserva IS NULL THROW 50020, N'La línea de reservación no existe o no está activa.', 1;
        IF @EstadoRes NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
        SET @Efectiva = IIF(@EstadoRes = 'CHECKIN' AND @Hoy > @Desde, @Hoy, @Desde);
        IF @Efectiva >= @Hasta THROW 50024, N'La estadía en esa habitación ya terminó.', 1;
        IF @IdHabitacionNueva = @IdHabAnt THROW 50025, N'La habitación nueva debe ser distinta a la actual.', 1;

        IF @IdHabitacionNueva IS NOT NULL
        BEGIN
            IF res.fn_HabitacionDisponible(@IdHabitacionNueva, @Efectiva, @Hasta, NULL) = 0
                THROW 50011, N'La habitación seleccionada no está disponible para esas fechas.', 1;
        END
        ELSE
        BEGIN
            SELECT TOP (1) @IdHabitacionNueva = h.IdHabitacion
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.Activa = 1 AND t.Activo = 1 AND h.IdHabitacion <> @IdHabAnt AND t.CapacidadMaxima >= @Ad + @Ni
              AND (@EstadoRes <> 'CHECKIN' OR h.Estado = 'DISPONIBLE')
              AND res.fn_HabitacionDisponible(h.IdHabitacion, @Efectiva, @Hasta, NULL) = 1
            ORDER BY IIF(t.IdTipoHabitacion = @IdTipoAnt, 0, 1), t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
            IF @IdHabitacionNueva IS NULL THROW 50010, N'No hay habitaciones disponibles para el cambio (hotel lleno).', 1;
        END
        IF @EstadoRes = 'CHECKIN' AND EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacionNueva AND Estado <> 'DISPONIBLE')
            THROW 50026, N'La habitación nueva no está lista (ocupada, en limpieza o mantenimiento).', 1;

        IF @Efectiva = @Desde
            UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA', MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;
        ELSE
            UPDATE res.ReservaHabitacion SET Estado = 'CAMBIADA', FechaHasta = @Efectiva, MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;

        INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase,
                                     PrecioNoche, PrecioPersonaExtra, IdReservaHabitacionOrigen, MotivoCambio)
        SELECT @IdReserva, h.IdHabitacion, @Efectiva, @Hasta, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra,
               @IdReservaHabitacion, @Motivo
        FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
        WHERE h.IdHabitacion = @IdHabitacionNueva;
        SET @Nueva = SCOPE_IDENTITY();
        EXEC res.sp_GenerarNoches @Nueva;                  -- tarifa del tipo nuevo con el % de temporada ya pactado

        -- Las tarjetas/QR de la habitación anterior dejan de abrir
        UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
        WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA';
        IF @EstadoRes = 'CHECKIN'
        BEGIN
            UPDATE hab.Habitacion SET Estado = 'LIMPIEZA' WHERE IdHabitacion = @IdHabAnt;
            UPDATE hab.Habitacion SET Estado = 'OCUPADA'  WHERE IdHabitacion = @IdHabitacionNueva;
        END
        EXEC res.sp_RecalcularReserva @IdReserva;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cambio en su reserva ', r.CodigoReserva),
               CONCAT(N'Su habitación fue cambiada a la ', h.Codigo, N' desde el ', CONVERT(CHAR(10), @Efectiva, 103),
                      N'. Nuevo total: ', dbo.fn_Colones(r.Total), N'.'), 'CAMBIO_RESERVA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
        CROSS JOIN hab.Habitacion h WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.CodigoReserva, h.Codigo AS HabitacionNueva, @TotalAntes AS TotalAnterior, r.Total AS TotalNuevo,
           r.Total - @TotalAntes AS Diferencia, r.AnticipoRequerido, r.MontoPagado,
           r.SaldoAnticipo AS AnticipoAdicionalPorPagar, r.SaldoTotal
    FROM res.Reserva r CROSS JOIN hab.Habitacion h
    WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_MantenimientoReservas @Silencioso BIT=0 AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 DECLARE @Af TABLE(IdReserva INT PRIMARY KEY,NuevoEstado VARCHAR(12) COLLATE DATABASE_DEFAULT);
 DECLARE @Venc TABLE(IdAbono INT PRIMARY KEY);
 DECLARE @tc INT=@@TRANCOUNT;
 BEGIN TRY
  IF @tc=0 BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  UPDATE res.Reserva SET Estado='EXPIRADA',FechaModificacion=SYSDATETIME() OUTPUT inserted.IdReserva,inserted.Estado INTO @Af WHERE Estado='PENDIENTE' AND FechaExpiracion<SYSDATETIME();
  UPDATE l SET Estado='CANCELADA' FROM res.ReservaHabitacion l JOIN @Af a ON a.IdReserva=l.IdReserva WHERE l.Estado='ACTIVA';
  UPDATE ab SET Estado='ANULADO' FROM res.Abono ab JOIN @Af a ON a.IdReserva=ab.IdReserva WHERE ab.Estado IN('PENDIENTE','VENCIDO');
  -- Una lectura de disponibilidad ya no confirma ausencias ni emite penalizaciones históricas.
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Reserva ',r.CodigoReserva,N' expirada'),N'Su reservación expiró porque no se recibió el anticipo a tiempo. Las habitaciones fueron liberadas.',
   'RESERVA_EXPIRADA',r.IdReserva FROM @Af a JOIN res.Reserva r ON r.IdReserva=a.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  UPDATE ab SET Estado='VENCIDO' OUTPUT inserted.IdAbono INTO @Venc FROM res.Abono ab JOIN res.Reserva r ON r.IdReserva=ab.IdReserva
   WHERE ab.Estado='PENDIENTE' AND ab.FechaLimite<SYSDATETIME() AND r.Estado IN('CONFIRMADA','CHECKIN');
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Abono vencido de la reserva ',r.CodigoReserva),
   CONCAT(N'El abono #',ab.Numero,N' por ',dbo.fn_Colones(ab.SaldoPendiente),N' venció el ',FORMAT(ab.FechaLimite,'dd/MM/yyyy HH:mm'),N'. Saldo total pendiente: ',dbo.fn_Colones(r.SaldoTotal),N'.'),
   'ABONO_VENCIDO',ab.IdAbono FROM @Venc v JOIN res.Abono ab ON ab.IdAbono=v.IdAbono JOIN res.Reserva r ON r.IdReserva=ab.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  IF @tc=0 COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 IF @Silencioso=0 SELECT NuevoEstado,COUNT(*) Cantidad FROM @Af GROUP BY NuevoEstado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- ---------- Facturación electrónica ----------
CREATE OR ALTER TRIGGER fac.trg_Factura_Control ON fac.Factura AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE Estado <> 'EMITIDA' OR EstadoHacienda <> 'PENDIENTE')
            THROW 50063, N'Todo comprobante nuevo se emite en estado EMITIDA y PENDIENTE de envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN fac.Factura o ON o.IdFactura = i.IdFacturaReferencia
                   WHERE i.TipoDocumento = 'NC'
                     AND (o.TipoDocumento = 'NC' OR o.Estado = 'ANULADA' OR o.IdReserva <> i.IdReserva OR o.Total <> i.Total))
            THROW 50170, N'La nota de crédito debe anular por el total un comprobante vigente de la misma reservación.', 1;
    END
    ELSE
    BEGIN
        IF UPDATE(Subtotal) OR UPDATE(Descuento) OR UPDATE(Impuesto) OR UPDATE(Total) OR UPDATE(IdReserva)
           OR UPDATE(IdCliente) OR UPDATE(FechaEmision) OR UPDATE(TipoFactura) OR UPDATE(TipoDocumento)
           OR UPDATE(Consecutivo) OR UPDATE(Clave) OR UPDATE(CodigoActividad) OR UPDATE(IdFacturaReferencia)
           OR UPDATE(ReceptorNombre) OR UPDATE(ReceptorTipoId) OR UPDATE(ReceptorIdentificacion) OR UPDATE(ReceptorCorreo)
           OR UPDATE(CondicionVenta) OR UPDATE(Moneda) OR UPDATE(TipoCambio)
            THROW 50064, N'Un comprobante emitido es inmutable: solo se paga, se anula con nota de crédito o se registra su envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('FACTURA', d.Estado, i.Estado) = 0)
            THROW 50065, N'Cambio de estado de factura no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.EstadoHacienda <> d.EstadoHacienda AND dbo.fn_TransicionValida('HACIENDA', d.EstadoHacienda, i.EstadoHacienda) = 0)
            THROW 50173, N'Cambio de estado ante Hacienda no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE d.EstadoHacienda <> 'PENDIENTE'
                     AND (ISNULL(i.XmlComprobante, 0x) <> ISNULL(d.XmlComprobante, 0x) OR ISNULL(i.MedioPago, '') <> ISNULL(d.MedioPago, '')))
            THROW 50174, N'El XML y el medio de pago de un comprobante ya enviado a Hacienda no se modifican.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA'
                     AND NOT EXISTS (SELECT 1 FROM fac.Factura nc WHERE nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'))
            THROW 50171, N'Un comprobante solo se anula emitiendo su nota de crédito (fac.sp_AnularFactura).', 1;

        -- Anulación: liberar pedidos para refacturar y notificar al cliente por correo
        UPDATE p SET Facturado = 0
        FROM coc.Pedido p
        WHERE p.IdPedido IN (SELECT fd.IdPedido FROM fac.FacturaDetalle fd
                             JOIN inserted i ON i.IdFactura = fd.IdFactura
                             JOIN deleted d  ON d.IdFactura = i.IdFactura
                             WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA');

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT i.ReceptorCorreo, CONCAT(N'Anulación del comprobante ', i.Consecutivo),
               CONCAT(N'Le informamos que el comprobante ', i.Consecutivo, N' por ', dbo.fn_Colones(i.Total),
                      N' fue anulado el ', FORMAT(i.FechaAnulacion, 'dd/MM/yyyy HH:mm'), N' mediante la nota de crédito ',
                      nc.Consecutivo, N'. Motivo: ', i.MotivoAnulacion),
               'FACTURA_ANULADA', i.IdFactura
        FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
        JOIN fac.Factura nc ON nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'
        WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA';
    END
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'fac.Factura', IIF(d.IdFactura IS NULL, 'INSERT', 'UPDATE'), i.IdFactura,
           CASE WHEN d.IdFactura IS NOT NULL THEN (SELECT d.Estado, d.EstadoHacienda FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.TipoDocumento, i.Consecutivo, i.Estado, i.EstadoHacienda, i.Total, i.MotivoAnulacion
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdFactura = i.IdFactura;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_RegistrarEstadoHacienda
    @IdFactura INT, @EstadoHacienda VARCHAR(10), @XmlComprobante VARBINARY(MAX) = NULL, @XmlRespuesta VARBINARY(MAX) = NULL,
    @Mensaje VARCHAR(500) = NULL, @MedioPago CHAR(2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS(SELECT 1 FROM fac.DatosComprobante WHERE IdFactura=@IdFactura AND Modalidad='NORMAL')
        THROW 50329,N'Una factura normal no utiliza el procesamiento electrónico simulado.',1;
    UPDATE fac.Factura
    SET EstadoHacienda         = @EstadoHacienda,
        XmlComprobante         = ISNULL(@XmlComprobante, XmlComprobante),
        MedioPago              = ISNULL(@MedioPago, MedioPago),
        XmlRespuesta           = ISNULL(@XmlRespuesta, XmlRespuesta),
        MensajeHacienda        = ISNULL(@Mensaje, MensajeHacienda),
        FechaEnvioHacienda     = IIF(@EstadoHacienda = 'ENVIADA', SYSDATETIME(), FechaEnvioHacienda),
        FechaRespuestaHacienda = IIF(@EstadoHacienda IN ('ACEPTADA','RECHAZADA'), SYSDATETIME(), FechaRespuestaHacienda)
    WHERE IdFactura = @IdFactura;
    IF @@ROWCOUNT = 0 THROW 50177, N'El comprobante no existe.', 1;
    -- 020: el cliente recibe la respuesta; el XML lo adjunta EnvioCorreosService
    IF @EstadoHacienda IN ('ACEPTADA','RECHAZADA')
        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT f.ReceptorCorreo,
               CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', IIF(f.TipoDocumento = 'NC', N'Nota de crédito ', N'Tiquete electrónico ')),
                      f.Consecutivo, IIF(@EstadoHacienda = 'ACEPTADA', N' aceptada', N' rechazada')),
               CONCAT(N'El comprobante ', f.Consecutivo, N' por ', dbo.fn_Colones(f.Total), N' fue ',
                      IIF(@EstadoHacienda = 'ACEPTADA', N'aceptado', N'rechazado'), N' en la validación (simulada). ',
                      ISNULL(f.MensajeHacienda, N''), N' Se adjunta el XML.'),
               'FACTURA_HACIENDA', f.IdFactura
        FROM fac.Factura f WHERE f.IdFactura = @IdFactura AND f.ReceptorCorreo IS NOT NULL;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Reserva_Notificaciones ON res.Reserva AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 -- 020: sin avisos por confirmación, check-in o check-out (los hace la misma Recepción)
 SELECT CONCAT('RESERVA:',i.IdReserva,':',CONVERT(VARCHAR(18),i.RowVer,1)),'RESERVA','MEDIA',
 CASE WHEN d.IdReserva IS NULL THEN N'Nueva reservación'
      WHEN i.Estado<>d.Estado AND i.Estado='CANCELADA' THEN N'Reservación cancelada'
      WHEN i.Estado<>d.Estado AND i.Estado='EXPIRADA' THEN N'Reservación expirada sin anticipo'
      WHEN i.Estado<>d.Estado AND i.Estado='NO_SHOW' THEN N'Reservación no presentada'
      ELSE N'Fechas de reservación cambiadas' END,
 CONCAT(i.CodigoReserva,N' · ',i.Estado),N'Recepción','recepcion','RECEPCION','RESERVA',i.IdReserva
 FROM inserted i LEFT JOIN deleted d ON d.IdReserva=i.IdReserva
 WHERE d.IdReserva IS NULL OR (i.Estado<>d.Estado AND i.Estado IN('CANCELADA','EXPIRADA','NO_SHOW'))
    OR i.FechaEntrada<>d.FechaEntrada OR i.FechaSalida<>d.FechaSalida;
 -- Una llegada reprogramada o atendida deja de producir recordatorios operativos futuros.
 UPDATE n SET FechaCancelacionUtc=SYSUTCDATETIME() FROM adm.Notificacion n JOIN inserted i ON i.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.FechaCancelacionUtc IS NULL
 AND (i.Estado NOT IN('PENDIENTE','CONFIRMADA') OR n.ClaveEvento NOT LIKE CONCAT('LLEGADA:',i.IdReserva,':',CONVERT(CHAR(8),i.FechaEntrada,112),':%'));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER coc.trg_Pedido_Notificaciones ON coc.Pedido AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)), 'PEDIDO',
 IIF(d.IdPedido IS NULL,'IMPORTANTE','MEDIA'),
 CASE WHEN d.IdPedido IS NULL THEN N'Pedido pendiente de aceptación'
      WHEN i.Estado='CANCELADO' AND d.Estado<>'CANCELADO' THEN N'Pedido cancelado' ELSE N'Pedido actualizado' END,
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Cocina','cocina','COCINA','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido
 -- 020: no se avisa cada etapa; sí el pedido nuevo, la cancelación y cambios de notas o lugar
 WHERE d.IdPedido IS NULL OR (i.Estado='CANCELADO' AND d.Estado<>'CANCELADO')
    OR ISNULL(i.Notas,N'')<>ISNULL(d.Notas,N'') OR ISNULL(i.Ubicacion,'')<>ISNULL(d.Ubicacion,'');
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('ENTREGA:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'PEDIDO','MEDIA',N'Pedido listo para entrega',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Servicio','servicio-a-la-habitacion','SERVICIO_HABITACION','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado='EMPAQUETADO' AND (d.IdPedido IS NULL OR d.Estado<>i.Estado);
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO_BAR:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'BAR','MEDIA',N'Pedido de bebidas cancelado',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Bar','cocteleria','COCTELERIA','PEDIDO',i.IdPedido
 -- 020: el bar ya recibe las líneas nuevas (trg_DetallePedido_Notificaciones); de las etapas solo importa la cancelación
 FROM inserted i JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado='CANCELADO' AND d.Estado<>'CANCELADO'
 AND EXISTS(SELECT 1 FROM coc.PedidoDetalle pd JOIN coc.ProductoMenu p ON p.IdProducto=pd.IdProducto JOIN coc.CategoriaMenu c ON c.IdCategoria=p.IdCategoria WHERE pd.IdPedido=i.IdPedido AND c.Area='BAR');
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: mientras haya una solicitud pendiente del mismo dato no se acepta otro cambio (ni del Jefe):
-- si cambiara, la solicitud ya no se podría aprobar (50267)
CREATE OR ALTER PROCEDURE adm.sp_ExigirSinSolicitudPendiente
    @Tipo VARCHAR(30), @Entidad VARCHAR(20), @IdEntidad INT = NULL, @Referencia VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Codigo VARCHAR(10), @msg NVARCHAR(300);
    SELECT TOP (1) @Codigo = CodigoSolicitud FROM adm.SolicitudAprobacion
    WHERE Estado = 'PENDIENTE' AND Tipo = @Tipo AND Entidad = @Entidad
      AND ((@IdEntidad IS NOT NULL AND IdEntidad = @IdEntidad) OR (@IdEntidad IS NULL AND Referencia = @Referencia));
    IF @Codigo IS NOT NULL
    BEGIN
        SET @msg = CONCAT(N'Hay una solicitud pendiente para este cambio (', @Codigo,
                          N'): espere la decisión del Jefe General o cancele la solicitud antes de modificarlo.');
        THROW 50269, @msg, 1;
    END
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Precio de un producto del menú (servicios adicionales, cargos a la habitación, bebidas): misma regla del 15 %
CREATE OR ALTER PROCEDURE coc.sp_SolicitarCambioPrecio
    @IdProducto INT, @Precio DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Anterior DECIMAL(12,2), @Nombre NVARCHAR(80), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    SELECT @Anterior = Precio, @Nombre = Nombre FROM coc.ProductoMenu WHERE IdProducto = @IdProducto;
    IF @Anterior IS NULL THROW 50259, N'El producto no existe.', 1;
    IF @Precio = @Anterior RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1 OR adm.fn_RequiereAprobacionPrecio(@Anterior, @Precio) = 0 RETURN;
    SET @Datos = (SELECT @IdProducto AS IdProducto, @Precio AS Precio, @Anterior AS PrecioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Precio de ', @Nombre, ': CRC ', FORMAT(@Anterior, 'N2', 'es-CR'), ' -> ', FORMAT(@Precio, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de precio registrado en Restaurante.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Tarifa del tipo de habitación: más de PCT_CAMBIO_TARIFA_APROBACION (15 %) en el precio por noche o por persona extra
-- requiere aprobación, salvo que lo haga el Jefe General. Devuelve NULL cuando el cambio se puede guardar directamente
CREATE OR ALTER PROCEDURE hab.sp_SolicitarCambioTarifa
    @IdTipoHabitacion INT, @PrecioNoche DECIMAL(12,2), @PrecioPersonaExtra DECIMAL(12,2), @Motivo VARCHAR(500) = NULL,
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @NocheAnt DECIMAL(12,2), @ExtraAnt DECIMAL(12,2), @Nombre NVARCHAR(60), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    SELECT @NocheAnt = PrecioNoche, @ExtraAnt = PrecioPersonaExtra, @Nombre = Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion;
    IF @NocheAnt IS NULL THROW 50280, N'El tipo de habitación no existe.', 1;
    IF @PrecioNoche = @NocheAnt AND @PrecioPersonaExtra = @ExtraAnt RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1
       OR (adm.fn_RequiereAprobacionPrecio(@NocheAnt, @PrecioNoche) = 0 AND adm.fn_RequiereAprobacionPrecio(@ExtraAnt, @PrecioPersonaExtra) = 0)
        RETURN;
    SET @Datos = (SELECT @IdTipoHabitacion AS IdTipoHabitacion, @PrecioNoche AS PrecioNoche, @PrecioPersonaExtra AS PrecioPersonaExtra,
                         @NocheAnt AS PrecioNocheAnterior, @ExtraAnt AS PrecioPersonaExtraAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Tarifa de ', @Nombre, ': noche CRC ', FORMAT(@NocheAnt, 'N2', 'es-CR'), ' -> ', FORMAT(@PrecioNoche, 'N2', 'es-CR'),
                               '; persona extra CRC ', FORMAT(@ExtraAnt, 'N2', 'es-CR'), ' -> ', FORMAT(@PrecioPersonaExtra, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de tarifa registrado en Habitaciones.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Salario: si cambia y quien lo pide no es el Jefe General, crea la solicitud; si no, devuelve NULL
-- (el backend guarda entonces el cambio normalmente)
CREATE OR ALTER PROCEDURE rh.sp_SolicitarCambioSalario
    @IdEmpleado INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoAnt VARCHAR(10), @MontoAnt DECIMAL(12,2), @Nombre VARCHAR(170), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'E';
    SELECT @TipoAnt = e.TipoSalario, @MontoAnt = e.MontoSalario, @Nombre = CONCAT(p.Nombre, ' ', p.Apellidos)
    FROM rh.Empleado e JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado WHERE e.IdEmpleado = @IdEmpleado;
    IF @TipoAnt IS NULL THROW 50272, N'El empleado no existe.', 1;
    IF @TipoSalario NOT IN ('MENSUAL','POR_HORA') OR @MontoSalario IS NULL OR @MontoSalario <= 0
        THROW 50271, N'El salario indicado no es válido.', 1;
    IF @TipoSalario = @TipoAnt AND @MontoSalario = @MontoAnt RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    SET @Datos = (SELECT @IdEmpleado AS IdEmpleado, @TipoSalario AS TipoSalario, @MontoSalario AS MontoSalario,
                         @TipoAnt AS TipoSalarioAnterior, @MontoAnt AS MontoSalarioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Salario de ', @Nombre, ': ', @TipoAnt, ' CRC ', FORMAT(@MontoAnt, 'N2', 'es-CR'), ' -> ', @TipoSalario, ' CRC ',
                               FORMAT(@MontoSalario, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Modificación de salario registrada en Empleados.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado, NULL, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Parámetro no sensible (o cambiado por el Jefe General): se guarda y @IdSolicitud queda NULL.
-- Parámetro sensible cambiado por otro usuario: se crea la solicitud y el valor no cambia todavía
CREATE OR ALTER PROCEDURE adm.sp_ActualizarParametro
    @Clave VARCHAR(50), @Valor DECIMAL(18,4), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Actual DECIMAL(18,4), @Sensible BIT, @Min DECIMAL(18,4), @Max DECIMAL(18,4), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SELECT @Actual = Valor, @Sensible = Sensible, @Min = ValorMinimo, @Max = ValorMaximo FROM dbo.Parametro WHERE Clave = @Clave;
    IF @Actual IS NULL THROW 50283, N'El parámetro no existe.', 1;
    IF @Valor IS NULL OR @Valor < 0 OR (@Min IS NOT NULL AND @Valor < @Min) OR (@Max IS NOT NULL AND @Valor > @Max)
    BEGIN
        SET @msg = CONCAT(N'Valor fuera de rango para ', @Clave,
                          IIF(@Min IS NULL, N'', CONCAT(N' (mínimo ', FORMAT(@Min, '0.####'), N')')),
                          IIF(@Max IS NULL, N'', CONCAT(N' (máximo ', FORMAT(@Max, '0.####'), N')')), N'.');
        THROW 50284, @msg, 1;
    END
    IF @Valor = @Actual RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave;   -- 020
    BEGIN TRY
        BEGIN TRAN;
        IF @Sensible = 1 AND adm.fn_EsJefe(@IdUsuario) = 0
        BEGIN
            SET @Datos = (SELECT @Clave AS Clave, @Valor AS Valor, @Actual AS ValorAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            SET @Resumen = CONCAT('Parámetro ', @Clave, ': ', FORMAT(@Actual, '0.####'), ' -> ', FORMAT(@Valor, '0.####'));
            SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio registrado en Configuración general.');
            EXEC adm.sp_CrearSolicitud 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        END
        ELSE
            UPDATE dbo.Parametro SET Valor = @Valor WHERE Clave = @Clave;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- ---------- Planilla ----------
-- Baja del empleado: pierde los roles del sistema y sus sesiones. Si no le queda ningún rol (no es cliente), el usuario se desactiva
CREATE OR ALTER TRIGGER rh.trg_Empleado_Validar ON rh.Empleado AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50120, N'Un empleado no puede pasar a otra persona.', 1;
    DECLARE @Baja TABLE (IdUsuario INT PRIMARY KEY);
    INSERT @Baja
    SELECT i.IdEmpleado FROM inserted i LEFT JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
    WHERE i.Activo = 0 AND (d.IdEmpleado IS NULL OR d.Activo = 1)
      AND EXISTS (SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario = i.IdEmpleado);
    -- 020: reingreso: vuelve el rol de su puesto y el usuario queda activo y sin bloqueo
    DECLARE @Alta TABLE (IdUsuario INT PRIMARY KEY, IdRol INT NULL);
    INSERT @Alta
    SELECT i.IdEmpleado, pu.IdRol FROM inserted i JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
    JOIN rh.Puesto pu ON pu.IdPuesto = i.IdPuesto
    WHERE i.Activo = 1 AND d.Activo = 0 AND EXISTS (SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario = i.IdEmpleado);
    IF EXISTS (SELECT 1 FROM @Alta)
    BEGIN
        INSERT seg.UsuarioRol(IdUsuario, IdRol)
        SELECT a.IdUsuario, a.IdRol FROM @Alta a JOIN seg.Rol r ON r.IdRol = a.IdRol AND r.Activo = 1 AND r.Ambito = 'SISTEMA'
        WHERE NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = a.IdUsuario AND ur.IdRol = a.IdRol);
        UPDATE u SET Activo = 1, IntentosFallidos = 0, BloqueadoHasta = NULL, SecurityStamp = NEWID()
        FROM seg.Usuario u JOIN @Alta a ON a.IdUsuario = u.IdUsuario
        WHERE EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = u.IdUsuario);
    END
    IF NOT EXISTS (SELECT 1 FROM @Baja) RETURN;
    DELETE ur FROM seg.UsuarioRol ur
    JOIN seg.Rol r  ON r.IdRol = ur.IdRol
    JOIN @Baja b    ON b.IdUsuario = ur.IdUsuario
    WHERE r.Ambito = 'SISTEMA';
    UPDATE t SET FechaRevocacion = SYSDATETIME()
    FROM seg.RefreshToken t JOIN @Baja b ON b.IdUsuario = t.IdUsuario WHERE t.FechaRevocacion IS NULL;
    UPDATE u SET SecurityStamp = NEWID(),
                 Activo = CASE WHEN EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = u.IdUsuario) THEN u.Activo ELSE 0 END
    FROM seg.Usuario u JOIN @Baja b ON b.IdUsuario = u.IdUsuario;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Descuento a la medida (fuera del catálogo): siempre pasa por el Jefe General
CREATE OR ALTER PROCEDURE res.sp_SolicitarDescuentoExtraordinario
    @IdReserva INT, @Tipo VARCHAR(10), @Valor DECIMAL(12,2), @AplicaA VARCHAR(19) = 'HOSPEDAJE', @Motivo VARCHAR(500),
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @Sub DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300),
            @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'E';
    IF @Tipo NOT IN ('PORCENTAJE','MONTO') OR @AplicaA NOT IN ('HOSPEDAJE','TODO','SERVICIO_HABITACION')
        THROW 50270, N'Tipo de descuento inválido (PORCENTAJE o MONTO; aplica a HOSPEDAJE, TODO o SERVICIO_HABITACION).', 1;
    IF @Valor IS NULL OR @Valor <= 0 OR (@Tipo = 'PORCENTAJE' AND @Valor > 100)
        THROW 50271, N'El valor del descuento no es válido.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado, @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
    IF @Tipo = 'MONTO' AND @AplicaA = 'HOSPEDAJE' AND @Valor > @Sub THROW 50271, N'El descuento no puede superar el monto del hospedaje.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Tipo AS Tipo, @Valor AS Valor, @AplicaA AS AplicaA FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Descuento extraordinario de ', IIF(@Tipo = 'PORCENTAJE', CONCAT(FORMAT(@Valor, '0.##'), ' %'),
                          CONCAT('CRC ', FORMAT(@Valor, 'N2', 'es-CR'))), ' en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DESCUENTO_EXTRAORDINARIO', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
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
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2', 'es-CR'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    -- Procedimientos internos: solo los llaman la facturación de estadía y la de penalización
    DENY EXECUTE ON fac.sp_AsignarMedioPago TO rol_api;
    DENY EXECUTE ON adm.sp_ExigirSinSolicitudPendiente TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(20,N'Correcciones de las pruebas integrales');
COMMIT;
GO
SET NOEXEC OFF;
GO
