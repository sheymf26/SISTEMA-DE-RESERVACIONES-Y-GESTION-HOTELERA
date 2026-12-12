-- SOLO lectura. No programa avisos, cambia pedidos ni ejecuta migraciones.
SET NOCOUNT ON;
SELECT Version,Nombre FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 17 ORDER BY Version;
SELECT v.Nombre,IIF(OBJECT_ID(v.Nombre) IS NULL,'FALTA','OK') Resultado
FROM(VALUES('coc.AceptacionPedido'),('coc.sp_CambiarEstadoPedido'),('coc.sp_AvanzarPedidoBar'),('adm.sp_EstadoEntregaNotificaciones'))v(Nombre);
SELECT COUNT(*) Habitaciones FROM hab.Habitacion;
IF OBJECT_ID('coc.AceptacionPedido','U') IS NOT NULL EXEC sys.sp_executesql N'
 SELECT COUNT(*) AceptacionesRegistradas FROM coc.AceptacionPedido;
 SELECT COUNT(*) AceptacionesDuplicadas FROM(SELECT IdPedido FROM coc.AceptacionPedido GROUP BY IdPedido HAVING COUNT(*)>1)d;
 SELECT COUNT(*) ResponsablesInconsistentes FROM coc.AceptacionPedido a JOIN coc.Pedido p ON p.IdPedido=a.IdPedido WHERE p.IdUsuarioCocina IS NULL OR p.IdUsuarioCocina<>a.IdUsuario;
 SELECT name RestriccionNoConfiable FROM sys.foreign_keys WHERE parent_object_id=OBJECT_ID(''coc.AceptacionPedido'') AND(is_disabled=1 OR is_not_trusted=1);
 SELECT COUNT(*) AvisosDuplicados FROM(SELECT ClaveEvento FROM adm.Notificacion GROUP BY ClaveEvento HAVING COUNT(*)>1)d;
 ';
