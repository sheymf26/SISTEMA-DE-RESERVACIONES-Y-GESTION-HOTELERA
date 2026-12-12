/* 018 — Estado operativo calculado, movimientos reales y ausencia confirmada.
   Preparación local: NO aplicar en Azure sin publicación coordinada y recuperación verificada.
   Requiere 017. sqlcmd -b -I -f 65001; una sola conexión. No cambia datos previos. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51800,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51801,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=18) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=17) THROW 51802,N'Aplique primero 017.',1;
IF dbo.fn_Param('HORA_CHECKIN') IS NULL OR dbo.fn_Param('HORA_CHECKIN') NOT BETWEEN 0 AND 23 OR dbo.fn_Param('HORA_CHECKOUT') IS NULL OR dbo.fn_Param('HORA_CHECKOUT') NOT BETWEEN 0 AND 23
 OR dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') IS NULL OR dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') NOT BETWEEN 0 AND 100 THROW 51804,N'Horarios o política de ausencia inválidos.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51803,N'Otra actualización está en curso.',1;
CREATE TABLE res.OperacionEstadia(
 IdOperacion BIGINT IDENTITY CONSTRAINT PK_OperacionEstadia PRIMARY KEY,
 IdReserva INT NOT NULL CONSTRAINT FK_OperacionEstadia_Reserva REFERENCES res.Reserva(IdReserva),
 Tipo VARCHAR(12) NOT NULL CONSTRAINT CK_OperacionEstadia_Tipo CHECK(Tipo IN('CHECKIN','CHECKOUT','NO_SHOW')),
 IdUsuario INT NOT NULL CONSTRAINT FK_OperacionEstadia_Usuario REFERENCES seg.Usuario(IdUsuario),
 FechaUtc DATETIME2(0) NOT NULL CONSTRAINT DF_OperacionEstadia_Fecha DEFAULT SYSUTCDATETIME(),
 Motivo NVARCHAR(500) NULL,IdFactura INT NULL CONSTRAINT FK_OperacionEstadia_Factura REFERENCES fac.Factura(IdFactura),
 PorcentajeRetencion DECIMAL(5,2) NULL,MontoRecibido DECIMAL(12,2) NULL,MontoRetenido DECIMAL(12,2) NULL,MaximoReembolsable DECIMAL(12,2) NULL,
 CONSTRAINT UQ_OperacionEstadia UNIQUE(IdReserva,Tipo),
 CONSTRAINT CK_OperacionEstadia_Ausencia CHECK(Tipo<>'NO_SHOW' OR (NULLIF(LTRIM(RTRIM(Motivo)),N'') IS NOT NULL
 AND PorcentajeRetencion BETWEEN 0 AND 100 AND MontoRecibido>=0 AND MontoRetenido>=0 AND MontoRetenido<=MontoRecibido AND MaximoReembolsable=MontoRecibido-MontoRetenido)));
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_OperacionEstadia_Inmutable ON res.OperacionEstadia AFTER UPDATE,DELETE AS
BEGIN THROW 50427,N'El historial de operaciones de estadía es inmutable.',1; END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_EstadosOperativosReserva(@AhoraUtc DATETIME2(0)) RETURNS TABLE AS RETURN
 SELECT r.IdReserva,r.Estado EstadoReserva,
 CONVERT(VARCHAR(30),CASE
 WHEN r.Estado='NO_SHOW' THEN IIF(a.IdOperacion IS NULL,'NO_SHOW_LEGADO','NO_SHOW')
 WHEN r.Estado IN('CHECKOUT','CANCELADA','EXPIRADA') THEN r.Estado
 WHEN r.Estado='CHECKIN' THEN CASE WHEN t.AhoraLocal>t.SalidaLocal THEN 'SALIDA_ATRASADA' WHEN t.Hoy=r.FechaSalida THEN 'SALIDA_PENDIENTE' ELSE 'HOSPEDADO' END
 WHEN r.Estado='PENDIENTE' AND r.FechaExpiracion<SYSDATETIME() THEN 'BLOQUEO_VENCIDO'
 WHEN t.Hoy>=r.FechaSalida THEN 'PLAZO_ESTADIA_VENCIDO'
 WHEN t.Hoy<r.FechaEntrada THEN 'RESERVA_FUTURA'
 WHEN t.AhoraLocal>t.EntradaLocal THEN 'LLEGADA_ATRASADA' ELSE 'LLEGADA_PENDIENTE' END) Situacion,
 CONVERT(VARCHAR(30),CASE WHEN r.Estado='CANCELADA' AND d.Estado IN('PENDIENTE','FALLIDA') THEN 'REEMBOLSO_PENDIENTE'
 WHEN r.Estado='CANCELADA' AND d.Estado='RECHAZADA' THEN 'REVISION_FINANCIERA'
 WHEN r.Estado IN('CANCELADA','EXPIRADA') THEN 'SIN_COBRO_PENDIENTE'
 WHEN r.Estado='NO_SHOW' THEN CASE WHEN a.IdOperacion IS NULL THEN 'REVISION_AUSENCIA' WHEN r.MontoPagado>a.MontoRetenido THEN 'REEMBOLSO_PENDIENTE' ELSE 'SIN_COBRO_PENDIENTE' END
 WHEN r.Estado='CHECKOUT' AND f.Total IS NULL THEN 'REVISION_FINANCIERA'
 WHEN r.Estado='CHECKOUT' THEN CASE WHEN r.MontoPagado<f.Total THEN 'PAGO_PENDIENTE' WHEN r.MontoPagado>f.Total THEN 'REEMBOLSO_PENDIENTE' ELSE 'PAGO_COMPLETO' END
 WHEN r.MontoPagado<r.Total THEN 'PAGO_PENDIENTE' ELSE 'PAGO_COMPLETO' END) EstadoPago,
 CONVERT(DECIMAL(12,2),CASE WHEN r.Estado IN('CANCELADA','EXPIRADA','NO_SHOW') THEN 0
 WHEN r.Estado='CHECKOUT' THEN IIF(f.Total>r.MontoPagado,f.Total-r.MontoPagado,0)
 ELSE IIF(r.Total>r.MontoPagado,r.Total-r.MontoPagado,0) END) SaldoPorCobrar,
 CONVERT(DECIMAL(12,2),CASE WHEN r.Estado='CANCELADA' AND d.Estado IN('PENDIENTE','FALLIDA') THEN d.MaximoReembolsable
 WHEN r.Estado='NO_SHOW' AND a.IdOperacion IS NOT NULL THEN IIF(r.MontoPagado>a.MontoRetenido,r.MontoPagado-a.MontoRetenido,0)
 WHEN r.Estado='CHECKOUT' THEN IIF(r.MontoPagado>f.Total,r.MontoPagado-f.Total,0) ELSE 0 END) SaldoAFavor,
 DATEADD(HOUR,6,t.EntradaLocal) EntradaPrevistaUtc,DATEADD(HOUR,6,t.SalidaLocal) SalidaPrevistaUtc,
 ci.FechaUtc CheckInRealUtc,co.FechaUtc CheckOutRealUtc,a.FechaUtc NoShowRealUtc,
 CONVERT(BIT,IIF((r.Estado IN('CHECKIN','CHECKOUT') AND ci.IdOperacion IS NULL) OR (r.Estado='NO_SHOW' AND a.IdOperacion IS NULL),1,0)) HistorialLegado,
 CONVERT(BIT,IIF(r.Estado='CONFIRMADA' AND r.MontoPagado>=r.Total AND t.Hoy>=r.FechaEntrada AND t.Hoy<r.FechaSalida
 AND EXISTS(SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdReserva=r.IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=t.Hoy AND l.FechaHasta>t.Hoy)
 AND NOT EXISTS(SELECT 1 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion=l.IdHabitacion WHERE l.IdReserva=r.IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=t.Hoy AND l.FechaHasta>t.Hoy AND h.Estado<>'DISPONIBLE'),1,0)) PuedeCheckIn,
 CONVERT(BIT,IIF(r.Estado='CONFIRMADA' AND t.Hoy>r.FechaEntrada,1,0)) PuedeNoShow,
 CONVERT(DECIMAL(5,2),CASE WHEN a.IdOperacion IS NOT NULL THEN a.PorcentajeRetencion WHEN r.Estado IN('PENDIENTE','CONFIRMADA') THEN dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') END) PorcentajeNoShow,
 CONVERT(DECIMAL(12,2),CASE WHEN a.IdOperacion IS NOT NULL THEN a.MontoRetenido WHEN r.Estado IN('PENDIENTE','CONFIRMADA') THEN ROUND(IIF(r.MontoPagado>0,r.MontoPagado,0)*dbo.fn_Param('PCT_PENALIZACION_NO_SHOW')/100,2) END) RetencionNoShow,
 @AhoraUtc ConsultaUtc
 FROM res.Reserva r
 CROSS APPLY(SELECT DATEADD(HOUR,-6,@AhoraUtc) AhoraLocal,CONVERT(DATE,DATEADD(HOUR,-6,@AhoraUtc)) Hoy,
 DATEADD(HOUR,CONVERT(INT,dbo.fn_Param('HORA_CHECKIN')),CONVERT(DATETIME2(0),r.FechaEntrada)) EntradaLocal,
 DATEADD(HOUR,CONVERT(INT,dbo.fn_Param('HORA_CHECKOUT')),CONVERT(DATETIME2(0),r.FechaSalida)) SalidaLocal)t
 LEFT JOIN res.OperacionEstadia ci ON ci.IdReserva=r.IdReserva AND ci.Tipo='CHECKIN'
 LEFT JOIN res.OperacionEstadia co ON co.IdReserva=r.IdReserva AND co.Tipo='CHECKOUT'
 LEFT JOIN res.OperacionEstadia a ON a.IdReserva=r.IdReserva AND a.Tipo='NO_SHOW'
 LEFT JOIN res.Cancelacion c ON c.IdReserva=r.IdReserva
 LEFT JOIN res.DevolucionCancelacion d ON d.IdCancelacion=c.IdCancelacion
 OUTER APPLY(SELECT TOP(1) fa.Total FROM fac.Factura fa WHERE fa.IdReserva=r.IdReserva AND fa.TipoDocumento<>'NC' AND fa.Estado<>'ANULADA' ORDER BY fa.IdFactura DESC)f;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER VIEW res.vEstadosOperativosReserva AS SELECT * FROM res.fn_EstadosOperativosReserva(SYSUTCDATETIME());
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckIn @IdReserva INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Salida DATE,@Total DECIMAL(12,2),@Pagado DECIMAL(12,2),
 @Hoy DATE=CONVERT(DATE,dbo.fn_AhoraCostaRica());
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Salida=FechaSalida,@Total=Total,@Pagado=MontoPagado FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado IS NULL THROW 50030,N'La reservación no existe.',1;
  IF @Estado='CHECKIN' AND EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='CHECKIN')
  BEGIN COMMIT; RETURN; END;
  IF @Estado<>'CONFIRMADA' THROW 50040,N'Solo se hace check-in de reservaciones confirmadas.',1;
  IF @Total>@Pagado
  BEGIN
   DECLARE @msg NVARCHAR(2048)=CONCAT(N'No es posible realizar el check-in. La reservación tiene un saldo pendiente de ₡',FORMAT(@Total-@Pagado,N'N2',N'es-CR'),N'.');
   THROW 50043,@msg,1;
  END;
  IF @Hoy<@Entrada OR @Hoy>=@Salida THROW 50041,N'El check-in solo puede hacerse dentro de las fechas reservadas.',1;
  IF NOT EXISTS(SELECT 1 FROM res.ReservaHabitacion WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaDesde<=@Hoy AND FechaHasta>@Hoy)
   THROW 50420,N'La reservación no tiene habitaciones activas para este día.',1;
  IF EXISTS(SELECT 1 FROM res.ReservaHabitacion l JOIN hab.Habitacion h WITH(UPDLOCK,HOLDLOCK) ON h.IdHabitacion=l.IdHabitacion
  WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=@Hoy AND l.FechaHasta>@Hoy AND h.Estado<>'DISPONIBLE')
   THROW 50042,N'Alguna habitación asignada no está lista. Asigne otra con el cambio de habitación.',1;
  UPDATE res.Reserva SET Estado='CHECKIN',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
  UPDATE h SET Estado='OCUPADA' FROM hab.Habitacion h JOIN res.ReservaHabitacion l ON l.IdHabitacion=h.IdHabitacion
   WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=@Hoy AND l.FechaHasta>@Hoy;
  INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario) VALUES(@IdReserva,'CHECKIN',@IdUsuario);
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 SELECT l.IdReservaHabitacion,h.Codigo,l.Adultos+l.Ninos Personas FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion=l.IdHabitacion WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA';
END;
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
   SET @Corte=IIF(@Hoy<@Salida,@Hoy,@Salida);
   IF @Corte<=@Entrada SET @Corte=DATEADD(DAY,1,@Entrada);
   IF @Corte<@Salida
   BEGIN
    UPDATE res.ReservaHabitacion SET Estado='CANCELADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaDesde>=@Corte;
    UPDATE res.ReservaHabitacion SET FechaHasta=@Corte WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaHasta>@Corte;
    UPDATE res.Reserva SET FechaSalida=@Corte WHERE IdReserva=@IdReserva;
   END;
   UPDATE res.ReservaHabitacion SET Estado='FINALIZADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
   EXEC res.sp_RecalcularReserva @IdReserva;
   EXEC fac.sp_GenerarFacturaEstadia @IdReserva,@IdUsuario,@Factura OUTPUT;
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
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Pago_AusenciaRetencion ON res.Pago AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM(SELECT IdReserva FROM inserted UNION SELECT IdReserva FROM deleted) x
 JOIN res.OperacionEstadia o ON o.IdReserva=x.IdReserva AND o.Tipo='NO_SHOW'
 CROSS APPLY(SELECT ISNULL(SUM(CASE WHEN Anulado=1 THEN 0 WHEN TipoMovimiento='REEMBOLSO' THEN -Monto ELSE Monto END),0) Neto FROM res.Pago WHERE IdReserva=x.IdReserva)p
 WHERE p.Neto<o.MontoRetenido) THROW 50424,N'El movimiento excede el reembolso disponible o reduce la retención registrada de la ausencia.',1;
END;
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
   CONCAT(N'El abono #',ab.Numero,N' por ',FORMAT(ab.SaldoPendiente,'N2'),N' venció el ',FORMAT(ab.FechaLimite,'dd/MM/yyyy HH:mm'),N'. Saldo total pendiente: ',FORMAT(r.SaldoTotal,'N2'),N'.'),
   'ABONO_VENCIDO',ab.IdAbono FROM @Venc v JOIN res.Abono ab ON ab.IdAbono=v.IdAbono JOIN res.Reserva r ON r.IdReserva=ab.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  IF @tc=0 COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 IF @Silencioso=0 SELECT NuevoEstado,COUNT(*) Cantidad FROM @Af GROUP BY NuevoEstado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ProgramarNotificaciones AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRANSACTION;
 DECLARE @ahora DATETIME2(0)=SYSUTCDATETIME(),@hora INT=ISNULL(CONVERT(INT,dbo.fn_Param('HORA_CHECKIN')),15);
 DECLARE @anterior DATETIME2(0);
 SELECT @anterior=UltimaRevisionUtc FROM adm.ControlNotificaciones WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
 IF @anterior>DATEADD(SECOND,-30,@ahora) BEGIN COMMIT; RETURN; END;
 IF @hora NOT BETWEEN 0 AND 23 SET @hora=15;
 UPDATE n SET FechaProgramadaUtc=DATEADD(SECOND,1,DATEADD(HOUR,6+@hora,CONVERT(DATETIME2(0),r.FechaEntrada)))
 FROM adm.Notificacion n JOIN res.Reserva r ON r.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.Tipo='LLEGADA_ATRASADA' AND n.FechaCancelacionUtc IS NULL
 AND n.FechaProgramadaUtc>@ahora AND r.Estado IN('PENDIENTE','CONFIRMADA')
 AND n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA')
 AND n.FechaProgramadaUtc<>DATEADD(SECOND,1,DATEADD(HOUR,6+@hora,CONVERT(DATETIME2(0),r.FechaEntrada)));
 -- No se inventa historial: los pendientes previos se identifican como detectados al activar el centro.
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,SoloJefe,Origen,IdOrigen)
 SELECT CONCAT('APROBACION:',s.IdSolicitud,':PENDIENTE'),'APROBACION','IMPORTANTE',N'Aprobación pendiente',
 CONCAT(s.CodigoSolicitud,N' · Pendiente detectada al activar el centro.'),N'Administración','aprobaciones','APROBACIONES',1,'APROBACION',s.IdSolicitud
 FROM adm.SolicitudAprobacion s WHERE s.Estado='PENDIENTE'
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('APROBACION:',s.IdSolicitud,':PENDIENTE'));
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO_INICIAL:',p.IdPedido),'PEDIDO','IMPORTANTE',N'Pedido pendiente detectado',
 CONCAT(N'Pedido #',p.IdPedido,N' · Pendiente detectado al activar el centro.'),N'Cocina','cocina','COCINA','PEDIDO',p.IdPedido
 FROM coc.Pedido p WHERE p.Estado='PENDIENTE' AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.Origen='PEDIDO' AND n.IdOrigen=p.IdPedido AND n.Modulo='COCINA');
 UPDATE n SET FechaCancelacionUtc=@ahora FROM adm.Notificacion n JOIN res.Reserva r ON r.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.FechaCancelacionUtc IS NULL
 AND (r.Estado NOT IN('PENDIENTE','CONFIRMADA') OR n.ClaveEvento NOT LIKE CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':%'));
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,FechaProgramadaUtc,Origen,IdOrigen)
 SELECT CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':',v.Tipo),v.Tipo,v.Prioridad,v.Titulo,
 CONCAT(r.CodigoReserva,N' · Ingreso previsto ',CONVERT(CHAR(10),r.FechaEntrada,120),N'. Verifique la operación en Recepción.'),
 N'Recepción','recepcion','RECEPCION',DATEADD(SECOND,IIF(v.Tipo='LLEGADA_ATRASADA',1,0),DATEADD(HOUR,6+v.Hora,CONVERT(DATETIME2(0),r.FechaEntrada))),'LLEGADA',r.IdReserva
 FROM res.Reserva r CROSS APPLY(VALUES('LLEGADA','MEDIA',N'Llegada prevista',0),('LLEGADA_ATRASADA','IMPORTANTE',N'Llegada pendiente después de la hora prevista',@hora))v(Tipo,Prioridad,Titulo,Hora)
 WHERE r.Estado IN('PENDIENTE','CONFIRMADA') AND r.FechaEntrada>=CONVERT(DATE,DATEADD(HOUR,-6,@ahora)) AND r.FechaEntrada<=DATEADD(DAY,30,CONVERT(DATE,DATEADD(HOUR,-6,@ahora)))
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':',v.Tipo));
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA'),'LLEGADA_ATRASADA','IMPORTANTE',
 N'Revisar llegada pendiente de fecha anterior',CONCAT(r.CodigoReserva,N' · Llegada prevista ',CONVERT(CHAR(10),r.FechaEntrada,120),N'. Ausencia no confirmada; requiere revisión de Recepción.'),
 N'Recepción','recepcion','RECEPCION','LLEGADA',r.IdReserva
 FROM res.Reserva r WHERE r.Estado IN('CONFIRMADA','PENDIENTE') AND r.FechaEntrada<CONVERT(DATE,DATEADD(HOUR,-6,@ahora))
 AND (r.Estado='CONFIRMADA' OR r.FechaExpiracion IS NULL OR r.FechaExpiracion>=SYSDATETIME())
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA'));
 -- Una nueva responsabilidad recibe avisos de operaciones todavía pendientes, no el historial privado completo.
 INSERT adm.NotificacionUsuario(IdUsuario,IdNotificacion)
 SELECT u.IdUsuario,n.IdNotificacion FROM adm.Notificacion n CROSS JOIN seg.Usuario u
 WHERE u.Activo=1 AND n.FechaCancelacionUtc IS NULL AND n.Modulo IS NOT NULL
 AND (n.SoloJefe=0 OR adm.fn_EsJefe(u.IdUsuario)=1) AND seg.fn_TienePermiso(u.IdUsuario,n.Modulo,'V')=1
 AND EXISTS(SELECT 1 FROM rh.Empleado e WHERE e.IdEmpleado=u.IdUsuario AND e.Activo=1)
 AND EXISTS(SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol rol ON rol.IdRol=ur.IdRol AND rol.Activo=1 WHERE ur.IdUsuario=u.IdUsuario AND rol.Ambito='SISTEMA')
 AND ((n.Origen='PEDIDO' AND n.Modulo='COCINA' AND EXISTS(SELECT 1 FROM coc.Pedido p WHERE p.IdPedido=n.IdOrigen AND p.Estado='PENDIENTE'))
 OR (n.Origen='APROBACION' AND n.SoloJefe=1 AND EXISTS(SELECT 1 FROM adm.SolicitudAprobacion a WHERE a.IdSolicitud=n.IdOrigen AND a.Estado='PENDIENTE'))
 OR (n.Origen='LLEGADA' AND EXISTS(SELECT 1 FROM res.Reserva r WHERE r.IdReserva=n.IdOrigen AND r.Estado IN('PENDIENTE','CONFIRMADA'))))
 AND NOT EXISTS(SELECT 1 FROM adm.NotificacionUsuario d WHERE d.IdUsuario=u.IdUsuario AND d.IdNotificacion=n.IdNotificacion);
 UPDATE adm.ControlNotificaciones SET UltimaRevisionUtc=@ahora WHERE Id=1;
 COMMIT;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ResumenNotificaciones @IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 IF NOT EXISTS(SELECT 1 FROM seg.Usuario u JOIN rh.Empleado e ON e.IdEmpleado=u.IdUsuario AND e.Activo=1
 JOIN seg.UsuarioRol ur ON ur.IdUsuario=u.IdUsuario JOIN seg.Rol r ON r.IdRol=ur.IdRol AND r.Activo=1
 WHERE u.IdUsuario=@IdUsuario AND u.Activo=1 AND r.Ambito='SISTEMA')
 THROW 50100,N'Esta operación requiere un empleado activo.',1;
 DECLARE @Hoy DATE=CONVERT(DATE,DATEADD(HOUR,-6,SYSUTCDATETIME()));
 SELECT COUNT(CASE WHEN FechaLecturaUtc IS NULL AND Disponible=1 THEN 1 END) SinLeer,
 COUNT(CASE WHEN FechaCalendario=@Hoy THEN 1 END) Hoy,
 COUNT(CASE WHEN FechaCalendario=DATEADD(DAY,-1,@Hoy) THEN 1 END) Ayer,
 COUNT(CASE WHEN Prioridad='IMPORTANTE' AND Disponible=1 THEN 1 END) Importantes,
 COUNT(FechaLecturaUtc) Leidas,ISNULL(MAX(IdNotificacion),0) UltimoId,
 ISNULL(CHECKSUM_AGG(BINARY_CHECKSUM(IdNotificacion,FechaLecturaUtc,FechaCancelacionUtc,FechaProgramadaUtc)),0) Huella
 FROM adm.fn_NotificacionesVisibles(@IdUsuario);
 -- Estos son pendientes OPERATIVOS, independientes de la lectura del aviso.
 SELECT 'cocina' Modulo,COUNT(*) Cantidad FROM coc.Pedido WHERE Estado='PENDIENTE' AND seg.fn_TienePermiso(@IdUsuario,'COCINA','V')=1
 UNION ALL SELECT 'aprobaciones',COUNT(*) FROM adm.SolicitudAprobacion WHERE Estado='PENDIENTE' AND adm.fn_EsJefe(@IdUsuario)=1 AND seg.fn_TienePermiso(@IdUsuario,'APROBACIONES','V')=1
 UNION ALL SELECT 'limpieza',COUNT(*) FROM hab.Habitacion WHERE Activa=1 AND Estado='LIMPIEZA' AND seg.fn_TienePermiso(@IdUsuario,'LIMPIEZA','V')=1
 UNION ALL SELECT 'mantenimiento',COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado IN('PENDIENTE','EN_PROCESO') AND seg.fn_TienePermiso(@IdUsuario,'MANTENIMIENTO','V')=1
 UNION ALL SELECT 'cocteleria',COUNT(*) FROM coc.PedidoDetalle d JOIN coc.Pedido p ON p.IdPedido=d.IdPedido
 JOIN coc.ProductoMenu pm ON pm.IdProducto=d.IdProducto JOIN coc.CategoriaMenu c ON c.IdCategoria=pm.IdCategoria
 LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle=d.IdPedidoDetalle
 WHERE c.Area='BAR' AND p.Estado NOT IN('ENTREGADO','CANCELADO') AND b.IdPedidoDetalle IS NULL AND seg.fn_TienePermiso(@IdUsuario,'COCTELERIA','V')=1
 UNION ALL SELECT 'servicio-a-la-habitacion',COUNT(*) FROM coc.Pedido WHERE Estado IN('EMPAQUETADO','EN_CAMINO') AND seg.fn_TienePermiso(@IdUsuario,'SERVICIO_HABITACION','V')=1
 UNION ALL SELECT 'pagos',COUNT(*) FROM res.DevolucionCancelacion WHERE Estado IN('PENDIENTE','FALLIDA') AND seg.fn_TienePermiso(@IdUsuario,'FACTURACION','V')=1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_EstadoEntregaNotificaciones @IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM seg.Usuario WHERE IdUsuario=@IdUsuario AND DebeCambiarPassword=1)
 THROW 50100,N'Complete el cambio de contraseña antes de recibir avisos.',1;
 EXEC adm.sp_ResumenNotificaciones @IdUsuario;
 -- Solo una huella, sin datos de pedidos ajenos. Cambiar lectura no cambia la lista de pendientes de Cocina.
 SELECT
 (SELECT CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',ISNULL(STRING_AGG(CONVERT(VARCHAR(MAX),CONCAT(p.IdPedido,':',CONVERT(VARCHAR(18),p.RowVer,1))),';') WITHIN GROUP(ORDER BY p.IdPedido),'')),2)
 FROM coc.Pedido p WHERE p.Estado NOT IN('ENTREGADO','CANCELADO') AND (seg.fn_TienePermiso(@IdUsuario,'COCINA','V')=1 OR seg.fn_TienePermiso(@IdUsuario,'SERVICIO_HABITACION','V')=1)) RevisionCocina,
 (SELECT CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',ISNULL(STRING_AGG(CONVERT(VARCHAR(MAX),CONCAT(r.IdReserva,':',CONVERT(VARCHAR(18),r.RowVer,1))),';') WITHIN GROUP(ORDER BY r.IdReserva),'')),2)
 FROM res.Reserva r WHERE seg.fn_TienePermiso(@IdUsuario,'RECEPCION','V')=1 OR seg.fn_TienePermiso(@IdUsuario,'RESERVAS','V')=1) RevisionRecepcion;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

-- La API no recibe SELECT directo de VersionEsquema. Solo se expone un conteo acotado,
-- sin SQL dinámico ni datos operativos; permite verificar salud con mínimo privilegio.
CREATE OR ALTER PROCEDURE res.sp_VerificarEsquemaAplicacion @VersionRequerida INT
WITH EXECUTE AS OWNER
AS
BEGIN
 SET NOCOUNT ON;
 IF @VersionRequerida IS NULL OR @VersionRequerida<11 OR @VersionRequerida>999999
  THROW 51820,N'Contrato de esquema inválido.',1;
 SELECT COUNT(*) AS [Value] FROM dbo.VersionEsquema WHERE Version BETWEEN 1 AND @VersionRequerida;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
 DENY INSERT,UPDATE,DELETE ON res.OperacionEstadia TO rol_api;
 GRANT SELECT ON res.vEstadosOperativosReserva TO rol_api;
 GRANT EXECUTE ON res.sp_RegistrarNoShow TO rol_api;
 GRANT EXECUTE ON res.sp_VerificarEsquemaAplicacion TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(18,N'Estados operativos y movimientos reales de estadía');
COMMIT;
GO
SET NOEXEC OFF;
GO
