-- Solo lectura. No ejecutar las pruebas con fixtures sobre Azure ni sobre HotelDB local real.
SET NOCOUNT ON;
SELECT Version, Nombre FROM dbo.VersionEsquema WHERE Version BETWEEN 12 AND 14 ORDER BY Version;
SELECT v.Nombre, IIF(OBJECT_ID(v.Nombre) IS NULL, 'FALTA', 'OK') AS Resultado
FROM (VALUES ('hab.sp_CheckIn'), ('res.VersionPoliticaCancelacion'), ('res.TramoPoliticaLegado'),
    ('res.AceptacionPoliticaCancelacion'), ('res.DevolucionCancelacion'), ('res.fn_PorcentajeCancelacionV2'),
    ('res.sp_PoliticaCancelacionActual'), ('res.sp_CondicionesPoliticaReserva'),
    ('res.sp_ConsultarDevolucionCancelacion'), ('res.sp_ProcesarDevolucionCancelacion'),
    ('res.trg_Pago_DevolucionCancelacion')) v(Nombre);
SELECT COUNT_BIG(*) AS Habitaciones FROM hab.Habitacion;
IF OBJECT_ID('res.DevolucionCancelacion', 'U') IS NOT NULL
BEGIN
    EXEC sys.sp_executesql N'
    SELECT Estado, COUNT_BIG(*) AS Cantidad, SUM(MaximoReembolsable) AS Maximo, SUM(MontoProcesado) AS Procesado
    FROM res.DevolucionCancelacion GROUP BY Estado;
    SELECT COUNT_BIG(*) AS DevolucionesInconsistentes
    FROM res.DevolucionCancelacion d JOIN res.Cancelacion c ON c.IdCancelacion=d.IdCancelacion
    LEFT JOIN res.Pago p ON p.IdPago=d.IdPago
    WHERE (d.Estado=''PROCESADA'' AND (p.IdPago IS NULL OR p.Anulado=1 OR p.TipoMovimiento<>''REEMBOLSO''
        OR p.IdReserva<>c.IdReserva OR p.Monto<>d.MontoProcesado OR d.MontoProcesado>d.MaximoReembolsable))
        OR d.MaximoReembolsable<>c.MontoReembolso;
    SELECT COUNT_BIG(*) AS ReservasNuevasSinAceptacion
    FROM res.Reserva r LEFT JOIN res.AceptacionPoliticaCancelacion a ON a.IdReserva=r.IdReserva
    WHERE r.VersionPoliticaCancelacion=2 AND (a.IdReserva IS NULL OR a.Version<>r.VersionPoliticaCancelacion OR a.IdCliente<>r.IdCliente);
    SELECT name AS RestriccionNoValidada FROM sys.foreign_keys
    WHERE parent_object_id IN (OBJECT_ID(''res.DevolucionCancelacion''), OBJECT_ID(''res.AceptacionPoliticaCancelacion''))
      AND (is_disabled=1 OR is_not_trusted=1);';
END;
