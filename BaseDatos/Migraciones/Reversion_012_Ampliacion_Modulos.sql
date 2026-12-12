/* Reversión de 012 (solo si el backend publicado debe volver a la versión anterior a 012).
   - Devuelve EXACTAMENTE las definiciones previas (HotelDB_Proyecto.sql = 011) de los 4 procedimientos ampliados.
   - Quita los 2 triggers nuevos que imponen reglas (salarios y correos omitidos).
   - NO borra tablas, columnas, módulos, roles ni datos creados con 012: el backend anterior los ignora y se
     conservan para no perder información (solicitudes, parqueo, limpiezas, cotizaciones...).
   - Quita el registro de la versión 12 para que 012 se pueda volver a aplicar (es idempotente).
   Ejecutar con: sqlcmd ... -b -I -f 65001 -i BaseDatos/Migraciones/Reversion_012_Ampliacion_Modulos.sql
   Para deshacer TODO (incluidos datos) la vía correcta es restaurar el respaldo o la copia a un punto en el
   tiempo tomada antes de aplicar 012 (ver README_012.md). */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12)
BEGIN
    PRINT N'La versión 12 no está registrada: no hay nada que revertir.';
    SET NOEXEC ON;
END
GO
BEGIN TRAN;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Definición previa a 012 de coc.sp_CrearPedido
CREATE OR ALTER PROCEDURE coc.sp_CrearPedido @IdReservaHabitacion INT, @Items VARCHAR(MAX), @Notas VARCHAR(300) = NULL,
                                    @IdClienteSolicitante INT = NULL, @IdPedido INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Det TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL);
    DECLARE @IdHab INT, @IdCliente INT, @EstadoRes VARCHAR(12), @EstadoLin VARCHAR(10), @MinPrep INT, @Cola INT;
    IF ISNULL(ISJSON(@Items), 0) = 0 THROW 50070, N'Detalle del pedido inválido.', 1;
    INSERT @Det(IdProducto, Cantidad)
    SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Items) WITH (IdProducto INT, Cantidad INT)
    WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
    IF NOT EXISTS (SELECT 1 FROM @Det) OR EXISTS (SELECT 1 FROM @Det WHERE Cantidad NOT BETWEEN 1 AND 50)
        THROW 50071, N'Cantidades inválidas (1 a 50 por producto).', 1;
    SELECT @IdHab = lin.IdHabitacion, @IdCliente = r.IdCliente, @EstadoRes = r.Estado, @EstadoLin = lin.Estado
    FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
    IF @IdHab IS NULL OR @EstadoRes <> 'CHECKIN' OR @EstadoLin <> 'ACTIVA'
        THROW 50072, N'Solo se puede pedir servicio a la habitación durante una estadía activa.', 1;
    IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        -- Verificación en tiempo real: bloquea los productos para que dos pedidos no se lleven la última unidad
        IF EXISTS (SELECT 1 FROM @Det d LEFT JOIN coc.ProductoMenu p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = d.IdProducto
                   WHERE p.IdProducto IS NULL OR p.Disponible = 0 OR (p.Stock IS NOT NULL AND p.Stock < d.Cantidad))
            THROW 50073, N'Uno o más productos no están disponibles o no hay existencias suficientes.', 1;
        SELECT @MinPrep = MAX(p.MinutosPreparacion) FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        SELECT @Cola = COUNT(*) FROM coc.Pedido WHERE Estado IN ('CONFIRMADO','EN_PREPARACION');
        INSERT coc.Pedido(IdReservaHabitacion, IdHabitacion, Notas, MinPreparacionEst, MinEmpaqueEst, MinEntregaEst)
        VALUES (@IdReservaHabitacion, @IdHab, @Notas,
                @MinPrep + @Cola * CAST(dbo.fn_Param('MIN_POR_PEDIDO_EN_COLA') AS INT),
                CAST(dbo.fn_Param('MIN_EMPAQUE') AS INT), CAST(dbo.fn_Param('MIN_ENTREGA') AS INT));
        SET @IdPedido = SCOPE_IDENTITY();
        INSERT coc.PedidoDetalle(IdPedido, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdPedido, d.IdProducto, d.Cantidad, p.Precio FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido = @IdPedido;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Definición previa a 012 de res.sp_CancelarReserva
CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica VARCHAR(80) COLLATE Modern_Spanish_CI_AS, PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
        SELECT @IdReserva, 'REEMBOLSO', @MetodoReembolso, MontoReembolso, 'CANCELACION', @IdUsuario
        FROM @Calc WHERE MontoReembolso > 0;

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
                      FORMAT(k.MontoRetenido, 'N2'), N'). Reembolso: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1, N' Se aplicó el beneficio de cliente frecuente.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM @Calc;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Definición previa a 012 de res.sp_RegistrarPago
CREATE OR ALTER PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Definición previa a 012 de hab.sp_CambiarEstadoHabitacion
CREATE OR ALTER PROCEDURE hab.sp_CambiarEstadoHabitacion @IdHabitacion INT, @Estado VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF @Estado = 'OCUPADA' THROW 50047, N'El estado OCUPADA solo lo asigna el check-in.', 1;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
        THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
    IF @Estado = 'FUERA_SERVICIO' AND EXISTS (
               SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
    UPDATE hab.Habitacion SET Estado = @Estado WHERE IdHabitacion = @IdHabitacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
DROP TRIGGER IF EXISTS rh.trg_Empleado_Salario;
DROP TRIGGER IF EXISTS dbo.trg_ColaCorreo_Preferencias;
DELETE FROM dbo.VersionEsquema WHERE Version = 12;
COMMIT;
PRINT N'Reversión de 012 aplicada: procedimientos previos restaurados y reglas nuevas desactivadas.';
GO
SET NOEXEC OFF;
GO
