-- SOLO lectura. No registra movimientos, avisos ni pagos. No ejecuta migraciones.
SET NOCOUNT ON;
SELECT Version,Nombre FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 18 ORDER BY Version;
SELECT v.Nombre,IIF(OBJECT_ID(v.Nombre) IS NULL,'FALTA','OK') Resultado
FROM(VALUES('res.OperacionEstadia'),('res.fn_EstadosOperativosReserva'),('res.vEstadosOperativosReserva'),
 ('res.sp_RegistrarNoShow'),('hab.sp_CheckIn'),('hab.sp_CheckOut'),('res.sp_MantenimientoReservas'),
 ('res.trg_OperacionEstadia_Inmutable'),('res.trg_Pago_AusenciaRetencion'),
 ('adm.sp_ProgramarNotificaciones'),('adm.sp_ResumenNotificaciones'),('adm.sp_EstadoEntregaNotificaciones'),('res.sp_VerificarEsquemaAplicacion'))v(Nombre);
SELECT COUNT(*) Habitaciones FROM hab.Habitacion;
IF OBJECT_ID('res.OperacionEstadia','U') IS NOT NULL EXEC sys.sp_executesql N'
 SELECT Tipo,COUNT(*) MovimientosRegistrados FROM res.OperacionEstadia GROUP BY Tipo;
 SELECT COUNT(*) MovimientosDuplicados FROM(SELECT IdReserva,Tipo FROM res.OperacionEstadia GROUP BY IdReserva,Tipo HAVING COUNT(*)>1)d;
 SELECT COUNT(*) AusenciasSinResumenValido FROM res.OperacionEstadia WHERE Tipo=''NO_SHOW'' AND
 (NULLIF(LTRIM(RTRIM(Motivo)),N'''') IS NULL OR PorcentajeRetencion IS NULL OR MontoRecibido IS NULL OR MontoRetenido IS NULL OR MaximoReembolsable IS NULL
 OR PorcentajeRetencion NOT BETWEEN 0 AND 100 OR MontoRecibido<0 OR MontoRetenido<0 OR MontoRetenido>MontoRecibido OR MaximoReembolsable<>MontoRecibido-MontoRetenido);
 SELECT COUNT(*) SalidasAnterioresAlIngreso FROM res.OperacionEstadia s JOIN res.OperacionEstadia i ON i.IdReserva=s.IdReserva AND i.Tipo=''CHECKIN'' WHERE s.Tipo=''CHECKOUT'' AND s.FechaUtc<i.FechaUtc;
 SELECT name RestriccionNoConfiable FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(''res.OperacionEstadia'') AND(is_disabled=1 OR is_not_trusted=1);
 SELECT name RestriccionNoConfiable FROM sys.check_constraints WHERE parent_object_id=OBJECT_ID(''res.OperacionEstadia'') AND(is_disabled=1 OR is_not_trusted=1);
 ';
IF OBJECT_ID('res.vEstadosOperativosReserva','V') IS NOT NULL EXEC sys.sp_executesql N'
 SELECT COUNT(*) ReservasSinEstadoOperativo FROM res.Reserva r WHERE NOT EXISTS(SELECT 1 FROM res.vEstadosOperativosReserva v WHERE v.IdReserva=r.IdReserva);
 SELECT COUNT(*) HospedajesInferidosSinCheckIn FROM res.vEstadosOperativosReserva WHERE Situacion IN(''HOSPEDADO'',''SALIDA_PENDIENTE'',''SALIDA_ATRASADA'') AND EstadoReserva<>''CHECKIN'';
 SELECT COUNT(*) FechasInventadasEnHistorialLegado FROM res.vEstadosOperativosReserva WHERE HistorialLegado=1 AND ((EstadoReserva IN(''CHECKIN'',''CHECKOUT'') AND CheckInRealUtc IS NOT NULL) OR (EstadoReserva=''NO_SHOW'' AND NoShowRealUtc IS NOT NULL));
 ';
