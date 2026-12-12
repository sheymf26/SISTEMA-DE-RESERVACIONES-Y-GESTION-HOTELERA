-- Solo lectura. No programa avisos, no ejecuta migraciones y no modifica registros.
SET NOCOUNT ON;
SELECT Version,Nombre FROM dbo.VersionEsquema WHERE Version BETWEEN 12 AND 16 ORDER BY Version;
SELECT v.Nombre,IIF(OBJECT_ID(v.Nombre) IS NULL,'FALTA','OK') Resultado FROM(VALUES
 ('adm.Notificacion'),('adm.NotificacionUsuario'),('adm.ControlNotificaciones'),
 ('adm.fn_NotificacionesVisibles'),('adm.sp_ListarNotificaciones'),('adm.sp_ResumenNotificaciones'),
 ('adm.sp_CalendarioNotificaciones'),('adm.sp_LeerNotificacion'),('adm.sp_CrearRecordatorio'),
 ('adm.sp_CancelarRecordatorio'),('adm.sp_ProgramarNotificaciones'),('adm.trg_Notificacion_Destinatarios'),
 ('res.trg_Reserva_Notificaciones'),('adm.trg_Aprobacion_Notificaciones'),('coc.trg_Pedido_Notificaciones'),
 ('coc.trg_DetallePedido_Notificaciones'),('coc.trg_Bar_Notificaciones'),('hab.trg_Habitacion_Notificaciones'),
 ('hab.trg_Mantenimiento_Notificaciones'),('hab.trg_Limpieza_Notificaciones'),('hab.trg_IncidenteParqueo_Notificaciones'),
 ('hab.trg_EstanciaParqueo_Notificaciones'),('fac.trg_Factura_Notificaciones'),('res.trg_Devolucion_Notificaciones'))v(Nombre);
SELECT COUNT(*) Habitaciones FROM hab.Habitacion;
IF OBJECT_ID('adm.Notificacion','U') IS NOT NULL EXEC sys.sp_executesql N'
 SELECT COUNT(*) Avisos FROM adm.Notificacion;
 SELECT COUNT(*) Destinatarios FROM adm.NotificacionUsuario;
 SELECT COUNT(*) PrioridadesInvalidas FROM adm.Notificacion WHERE Prioridad NOT IN(''IMPORTANTE'',''MEDIA'',''NO_IMPORTANTE'');
 SELECT COUNT(*) ClavesDuplicadas FROM(SELECT ClaveEvento FROM adm.Notificacion GROUP BY ClaveEvento HAVING COUNT(*)>1)d;
 SELECT COUNT(*) DestinatariosDuplicados FROM(SELECT IdUsuario,IdNotificacion FROM adm.NotificacionUsuario GROUP BY IdUsuario,IdNotificacion HAVING COUNT(*)>1)d;
 SELECT name RestriccionNoConfiable FROM sys.foreign_keys WHERE parent_object_id IN(OBJECT_ID(''adm.Notificacion''),OBJECT_ID(''adm.NotificacionUsuario'')) AND (is_disabled=1 OR is_not_trusted=1);
 SELECT name TriggerDeshabilitado FROM sys.triggers WHERE name LIKE ''%[_]Notificaciones'' AND is_disabled=1;
 SELECT UltimaRevisionUtc FROM adm.ControlNotificaciones WHERE Id=1;
 ';
