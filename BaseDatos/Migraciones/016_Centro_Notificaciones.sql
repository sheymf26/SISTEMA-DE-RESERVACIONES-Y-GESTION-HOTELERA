/* 016 — Centro persistente de notificaciones. Preparación local; NO aplicar en Azure todavía.
   sqlcmd -b -I -f 65001; misma conexión; recuperación verificada; requiere 015.
   No cambia registros del hotel, roles ni permisos existentes. Fechas nuevas en UTC. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51600,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51601,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=16) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=15) THROW 51602,N'Aplique primero 015.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51603,N'Otra actualización está en curso.',1;
CREATE TABLE adm.Notificacion(
 IdNotificacion BIGINT IDENTITY PRIMARY KEY,
 ClaveEvento VARCHAR(180) NOT NULL CONSTRAINT UQ_Notificacion_Evento UNIQUE,
 Tipo VARCHAR(30) NOT NULL,
 Prioridad VARCHAR(15) NOT NULL CONSTRAINT CK_Notificacion_Prioridad CHECK(Prioridad IN('IMPORTANTE','MEDIA','NO_IMPORTANTE')),
 Titulo NVARCHAR(160) NOT NULL, Descripcion NVARCHAR(600) NOT NULL,
 Departamento NVARCHAR(50) NOT NULL, Ruta VARCHAR(60) NOT NULL,
 Modulo VARCHAR(30) NULL, SoloJefe BIT NOT NULL DEFAULT 0,
 IdDestinatario INT NULL REFERENCES seg.Usuario(IdUsuario),
 FechaCreacionUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
 FechaProgramadaUtc DATETIME2(0) NULL, FechaCancelacionUtc DATETIME2(0) NULL,
 Origen VARCHAR(30) NULL, IdOrigen INT NULL,
 CONSTRAINT CK_Notificacion_Audiencia CHECK(Modulo IS NOT NULL OR IdDestinatario IS NOT NULL),
 CONSTRAINT CK_Notificacion_Ruta CHECK(Ruta IN('notificaciones','reservaciones','recepcion','cocina','cocteleria','servicio-a-la-habitacion','aprobaciones','mantenimiento','limpieza','parqueos','pagos','facturacion','nomina')));
CREATE TABLE adm.NotificacionUsuario(
 IdUsuario INT NOT NULL REFERENCES seg.Usuario(IdUsuario),
 IdNotificacion BIGINT NOT NULL REFERENCES adm.Notificacion(IdNotificacion),
 FechaLecturaUtc DATETIME2(0) NULL,
 CONSTRAINT PK_NotificacionUsuario PRIMARY KEY(IdUsuario,IdNotificacion));
CREATE INDEX IX_NotificacionUsuario_Evento ON adm.NotificacionUsuario(IdNotificacion,IdUsuario);
CREATE INDEX IX_Notificacion_Fecha ON adm.Notificacion(FechaCreacionUtc,IdNotificacion);
CREATE INDEX IX_Notificacion_Programada ON adm.Notificacion(FechaProgramadaUtc) WHERE FechaProgramadaUtc IS NOT NULL;
CREATE INDEX IX_Notificacion_Origen ON adm.Notificacion(Origen,IdOrigen);
CREATE TABLE adm.ControlNotificaciones(Id TINYINT PRIMARY KEY CHECK(Id=1), UltimaRevisionUtc DATETIME2(0) NULL);
INSERT adm.ControlNotificaciones(Id) VALUES(1);
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER adm.trg_Notificacion_Destinatarios ON adm.Notificacion AFTER INSERT AS
BEGIN
 SET NOCOUNT ON;
 -- EXISTS evita duplicados cuando el empleado tiene varios roles. La audiencia se congela al crear el aviso.
 INSERT adm.NotificacionUsuario(IdUsuario,IdNotificacion)
 SELECT u.IdUsuario,i.IdNotificacion FROM inserted i JOIN seg.Usuario u ON u.Activo=1
 WHERE EXISTS(SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol AND r.Activo=1
              WHERE ur.IdUsuario=u.IdUsuario AND r.Ambito='SISTEMA')
 AND EXISTS(SELECT 1 FROM rh.Empleado e WHERE e.IdEmpleado=u.IdUsuario AND e.Activo=1)
 AND (i.IdDestinatario IS NULL OR i.IdDestinatario=u.IdUsuario)
 AND (i.Modulo IS NULL OR seg.fn_TienePermiso(u.IdUsuario,i.Modulo,'V')=1)
 AND (i.SoloJefe=0 OR adm.fn_EsJefe(u.IdUsuario)=1);
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION adm.fn_NotificacionesVisibles(@IdUsuario INT) RETURNS TABLE AS RETURN
 SELECT n.*,d.FechaLecturaUtc,
   CONVERT(DATE,DATEADD(HOUR,-6,COALESCE(n.FechaProgramadaUtc,n.FechaCreacionUtc))) FechaCalendario,
   CONVERT(BIT,IIF(n.FechaCancelacionUtc IS NULL AND (n.FechaProgramadaUtc IS NULL OR n.FechaProgramadaUtc<=SYSUTCDATETIME()),1,0)) Disponible
 FROM adm.Notificacion n JOIN adm.NotificacionUsuario d ON d.IdNotificacion=n.IdNotificacion AND d.IdUsuario=@IdUsuario
 JOIN seg.Usuario u ON u.IdUsuario=d.IdUsuario AND u.Activo=1
 WHERE (n.Modulo IS NULL OR seg.fn_TienePermiso(@IdUsuario,n.Modulo,'V')=1)
 AND EXISTS(SELECT 1 FROM rh.Empleado e WHERE e.IdEmpleado=@IdUsuario AND e.Activo=1)
 AND (n.SoloJefe=0 OR adm.fn_EsJefe(@IdUsuario)=1)
 AND EXISTS(SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol AND r.Activo=1
            WHERE ur.IdUsuario=@IdUsuario AND r.Ambito='SISTEMA');
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarNotificaciones @IdUsuario INT,@Vista VARCHAR(15)='TODAS',@Prioridad VARCHAR(15)=NULL,
 @Tipo VARCHAR(30)=NULL,@Departamento NVARCHAR(50)=NULL,@Fecha DATE=NULL,@Pagina INT=1,@Tamano INT=20 AS
BEGIN
 SET NOCOUNT ON;
 IF @Pagina<1 OR @Pagina>100000 OR @Tamano NOT BETWEEN 1 AND 100 OR @Vista NOT IN('TODAS','SIN_LEER','HOY','AYER','IMPORTANTES','LEIDAS','FUTURAS')
 THROW 50400,N'Filtro de notificaciones inválido.',1;
 DECLARE @Hoy DATE=CONVERT(DATE,DATEADD(HOUR,-6,SYSUTCDATETIME()));
 SELECT IdNotificacion,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,FechaCreacionUtc,FechaProgramadaUtc,FechaCancelacionUtc,
 FechaLecturaUtc,FechaCalendario,Disponible,COUNT(*) OVER() TotalRegistros
 FROM adm.fn_NotificacionesVisibles(@IdUsuario)
 WHERE (@Fecha IS NULL OR FechaCalendario=@Fecha) AND (@Prioridad IS NULL OR Prioridad=@Prioridad)
 AND (@Tipo IS NULL OR Tipo=@Tipo) AND (@Departamento IS NULL OR Departamento=@Departamento)
 AND (@Vista='TODAS' OR (@Vista='SIN_LEER' AND FechaLecturaUtc IS NULL AND Disponible=1)
 OR (@Vista='HOY' AND FechaCalendario=@Hoy) OR (@Vista='AYER' AND FechaCalendario=DATEADD(DAY,-1,@Hoy))
 OR (@Vista='IMPORTANTES' AND Prioridad='IMPORTANTE') OR (@Vista='LEIDAS' AND FechaLecturaUtc IS NOT NULL)
 OR (@Vista='FUTURAS' AND FechaProgramadaUtc>SYSUTCDATETIME() AND FechaCancelacionUtc IS NULL))
 ORDER BY COALESCE(FechaProgramadaUtc,FechaCreacionUtc) DESC,IdNotificacion DESC
 OFFSET (@Pagina-1)*@Tamano ROWS FETCH NEXT @Tamano ROWS ONLY;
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
 ISNULL(CHECKSUM_AGG(BINARY_CHECKSUM(IdNotificacion,FechaLecturaUtc,FechaCancelacionUtc)),0) Huella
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
CREATE OR ALTER PROCEDURE adm.sp_CalendarioNotificaciones @IdUsuario INT,@Mes DATE AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @Inicio DATE=DATEFROMPARTS(YEAR(@Mes),MONTH(@Mes),1),@Fin DATE=DATEADD(MONTH,1,DATEFROMPARTS(YEAR(@Mes),MONTH(@Mes),1));
 SELECT FechaCalendario Fecha,COUNT(*) Cantidad,
 COUNT(CASE WHEN Prioridad='IMPORTANTE' AND FechaCancelacionUtc IS NULL THEN 1 END) Importantes,
 COUNT(CASE WHEN FechaProgramadaUtc>SYSUTCDATETIME() AND FechaCancelacionUtc IS NULL THEN 1 END) Programadas
 FROM adm.fn_NotificacionesVisibles(@IdUsuario) WHERE FechaCalendario>=@Inicio AND FechaCalendario<@Fin GROUP BY FechaCalendario;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_LeerNotificacion @IdUsuario INT,@IdNotificacion BIGINT=NULL,@Hasta BIGINT=NULL AS
BEGIN
 SET NOCOUNT ON;
 IF @IdNotificacion IS NULL AND @Hasta IS NULL THROW 50400,N'Indique un aviso o el límite de lectura.',1;
 IF @IdNotificacion IS NOT NULL AND NOT EXISTS(SELECT 1 FROM adm.fn_NotificacionesVisibles(@IdUsuario) WHERE IdNotificacion=@IdNotificacion AND Disponible=1)
 THROW 50401,N'Notificación no disponible.',1;
 UPDATE d SET FechaLecturaUtc=SYSUTCDATETIME() FROM adm.NotificacionUsuario d
 JOIN adm.fn_NotificacionesVisibles(@IdUsuario) n ON n.IdNotificacion=d.IdNotificacion
 WHERE d.IdUsuario=@IdUsuario AND d.FechaLecturaUtc IS NULL AND n.Disponible=1
 AND ((@IdNotificacion IS NOT NULL AND d.IdNotificacion=@IdNotificacion) OR (@IdNotificacion IS NULL AND d.IdNotificacion<=@Hasta));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_CrearRecordatorio @IdUsuario INT,@Clave UNIQUEIDENTIFIER,@Titulo NVARCHAR(160),@Descripcion NVARCHAR(600),
 @Prioridad VARCHAR(15),@FechaProgramadaUtc DATETIME2(0) AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF NOT EXISTS(SELECT 1 FROM seg.Usuario u JOIN seg.UsuarioRol ur ON ur.IdUsuario=u.IdUsuario JOIN seg.Rol r ON r.IdRol=ur.IdRol AND r.Activo=1
 WHERE u.IdUsuario=@IdUsuario AND u.Activo=1 AND r.Ambito='SISTEMA')
 OR NOT EXISTS(SELECT 1 FROM rh.Empleado e WHERE e.IdEmpleado=@IdUsuario AND e.Activo=1)
 THROW 50100,N'Esta operación requiere un empleado activo.',1;
 IF @Clave IS NULL OR @Clave='00000000-0000-0000-0000-000000000000' OR NULLIF(LTRIM(RTRIM(@Titulo)),N'') IS NULL
 OR NULLIF(LTRIM(RTRIM(@Descripcion)),N'') IS NULL OR @Prioridad IS NULL OR @Prioridad NOT IN('IMPORTANTE','MEDIA','NO_IMPORTANTE') OR @FechaProgramadaUtc IS NULL
 THROW 50400,N'Recordatorio inválido: debe programarse dentro de los próximos dos años.',1;
 BEGIN TRANSACTION;
 DECLARE @key VARCHAR(180)=CONCAT('RECORDATORIO:',@IdUsuario,':',CONVERT(VARCHAR(36),@Clave));
 IF EXISTS(SELECT 1 FROM adm.Notificacion WITH(UPDLOCK,HOLDLOCK) WHERE ClaveEvento=@key)
 BEGIN
   IF NOT EXISTS(SELECT 1 FROM adm.Notificacion WHERE ClaveEvento=@key AND Titulo COLLATE Latin1_General_100_BIN2=LTRIM(RTRIM(@Titulo)) COLLATE Latin1_General_100_BIN2
      AND Descripcion COLLATE Latin1_General_100_BIN2=LTRIM(RTRIM(@Descripcion)) COLLATE Latin1_General_100_BIN2 AND Prioridad=@Prioridad AND FechaProgramadaUtc=@FechaProgramadaUtc)
      THROW 50402,N'La clave ya corresponde a otro recordatorio. No se sobrescribió.',1;
   SELECT IdNotificacion FROM adm.Notificacion WHERE ClaveEvento=@key;
   COMMIT; RETURN;
 END;
 IF @FechaProgramadaUtc<=SYSUTCDATETIME() OR @FechaProgramadaUtc>DATEADD(YEAR,2,SYSUTCDATETIME())
 THROW 50400,N'Programe el recordatorio dentro de los próximos dos años.',1;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,IdDestinatario,FechaProgramadaUtc,Origen)
 VALUES(@key,'RECORDATORIO',@Prioridad,LTRIM(RTRIM(@Titulo)),LTRIM(RTRIM(@Descripcion)),N'Personal','notificaciones',@IdUsuario,@FechaProgramadaUtc,'PERSONAL');
 SELECT IdNotificacion FROM adm.Notificacion WHERE ClaveEvento=@key;
 COMMIT;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_CancelarRecordatorio @IdUsuario INT,@IdNotificacion BIGINT AS
BEGIN
 SET NOCOUNT ON;
 IF NOT EXISTS(SELECT 1 FROM adm.fn_NotificacionesVisibles(@IdUsuario) WHERE IdNotificacion=@IdNotificacion AND Origen='PERSONAL' AND IdDestinatario=@IdUsuario)
 THROW 50401,N'Recordatorio no disponible.',1;
 UPDATE adm.Notificacion SET FechaCancelacionUtc=COALESCE(FechaCancelacionUtc,SYSUTCDATETIME())
 WHERE IdNotificacion=@IdNotificacion AND IdDestinatario=@IdUsuario AND Origen='PERSONAL';
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Reserva_Notificaciones ON res.Reserva AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('RESERVA:',i.IdReserva,':',CONVERT(VARCHAR(18),i.RowVer,1)),'RESERVA','MEDIA',
 CASE WHEN d.IdReserva IS NULL THEN N'Nueva reservación' ELSE N'Cambio de reservación' END,
 CONCAT(i.CodigoReserva,N' · ',i.Estado),N'Recepción','recepcion','RECEPCION','RESERVA',i.IdReserva
 FROM inserted i LEFT JOIN deleted d ON d.IdReserva=i.IdReserva
 WHERE d.IdReserva IS NULL OR i.Estado<>d.Estado OR i.FechaEntrada<>d.FechaEntrada OR i.FechaSalida<>d.FechaSalida;
 -- Una llegada reprogramada o atendida deja de producir recordatorios operativos futuros.
 UPDATE n SET FechaCancelacionUtc=SYSUTCDATETIME() FROM adm.Notificacion n JOIN inserted i ON i.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.FechaCancelacionUtc IS NULL
 AND (i.Estado NOT IN('PENDIENTE','CONFIRMADA') OR n.ClaveEvento NOT LIKE CONCAT('LLEGADA:',i.IdReserva,':',CONVERT(CHAR(8),i.FechaEntrada,112),':%'));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER adm.trg_Aprobacion_Notificaciones ON adm.SolicitudAprobacion AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,SoloJefe,Origen,IdOrigen)
 SELECT CONCAT('APROBACION:',i.IdSolicitud,':',i.Estado),'APROBACION','IMPORTANTE',N'Aprobación pendiente',
 CONCAT(i.CodigoSolicitud,N' · ',i.Resumen),N'Administración','aprobaciones','APROBACIONES',1,'APROBACION',i.IdSolicitud
 FROM inserted i LEFT JOIN deleted d ON d.IdSolicitud=i.IdSolicitud WHERE d.IdSolicitud IS NULL AND i.Estado='PENDIENTE';
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,IdDestinatario,Origen,IdOrigen)
 SELECT CONCAT('RESOLUCION:',i.IdSolicitud,':',i.Estado),'APROBACION','NO_IMPORTANTE',N'Solicitud actualizada',
 CONCAT(i.CodigoSolicitud,N' · ',i.Estado),N'Administración','aprobaciones',i.SolicitadoPor,'APROBACION',i.IdSolicitud
 FROM inserted i JOIN deleted d ON d.IdSolicitud=i.IdSolicitud WHERE i.Estado<>d.Estado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER coc.trg_Pedido_Notificaciones ON coc.Pedido AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)), 'PEDIDO',
 IIF(i.Estado='PENDIENTE','IMPORTANTE','MEDIA'),
 IIF(i.Estado='PENDIENTE',N'Pedido pendiente de aceptación',N'Pedido actualizado'),
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Cocina','cocina','COCINA','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido
 WHERE d.IdPedido IS NULL OR i.Estado<>d.Estado OR ISNULL(i.Notas,N'')<>ISNULL(d.Notas,N'') OR ISNULL(i.Ubicacion,'')<>ISNULL(d.Ubicacion,'');
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('ENTREGA:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'PEDIDO','MEDIA',N'Pedido listo para entrega',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Servicio','servicio-a-la-habitacion','SERVICIO_HABITACION','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado='EMPAQUETADO' AND (d.IdPedido IS NULL OR d.Estado<>i.Estado);
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO_BAR:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'BAR','MEDIA',N'Pedido de bebidas actualizado',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Bar','cocteleria','COCTELERIA','PEDIDO',i.IdPedido
 FROM inserted i JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado<>d.Estado
 AND EXISTS(SELECT 1 FROM coc.PedidoDetalle pd JOIN coc.ProductoMenu p ON p.IdProducto=pd.IdProducto JOIN coc.CategoriaMenu c ON c.IdCategoria=p.IdCategoria WHERE pd.IdPedido=i.IdPedido AND c.Area='BAR');
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER coc.trg_DetallePedido_Notificaciones ON coc.PedidoDetalle AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('LINEA_BAR:',v.IdPedido,':',CONVERT(VARCHAR(36),NEWID())),'BAR','IMPORTANTE',N'Líneas de bebidas registradas o modificadas',
 CONCAT(N'Pedido #',v.IdPedido,N' · Revise sus bebidas pendientes.'),N'Bar','cocteleria','COCTELERIA','PEDIDO',v.IdPedido
 FROM (SELECT DISTINCT COALESCE(i.IdPedido,d.IdPedido) IdPedido
       FROM inserted i FULL JOIN deleted d ON d.IdPedidoDetalle=i.IdPedidoDetalle
       JOIN coc.ProductoMenu pm ON pm.IdProducto=COALESCE(i.IdProducto,d.IdProducto) JOIN coc.CategoriaMenu c ON c.IdCategoria=pm.IdCategoria AND c.Area='BAR'
       WHERE i.IdPedidoDetalle IS NULL OR d.IdPedidoDetalle IS NULL OR i.Cantidad<>d.Cantidad OR i.IdProducto<>d.IdProducto OR ISNULL(i.Notas,N'')<>ISNULL(d.Notas,N''))v
 ;
 -- En Cocina el alta del pedido ya emite un aviso. Las líneas iniciales no repiten ese mismo evento.
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('LINEAS_COCINA:',v.IdPedido,':',CONVERT(VARCHAR(36),NEWID())),'PEDIDO','MEDIA',N'Líneas del pedido modificadas',
 CONCAT(N'Pedido #',v.IdPedido,N' · Revise los cambios.'),N'Cocina','cocina','COCINA','PEDIDO',v.IdPedido
 FROM (SELECT DISTINCT COALESCE(i.IdPedido,d.IdPedido) IdPedido
       FROM inserted i FULL JOIN deleted d ON d.IdPedidoDetalle=i.IdPedidoDetalle
       JOIN coc.ProductoMenu pm ON pm.IdProducto=COALESCE(i.IdProducto,d.IdProducto) JOIN coc.CategoriaMenu c ON c.IdCategoria=pm.IdCategoria AND c.Area='COCINA'
       WHERE i.IdPedidoDetalle IS NULL OR (d.IdPedidoDetalle IS NOT NULL AND (i.Cantidad<>d.Cantidad OR i.IdProducto<>d.IdProducto OR ISNULL(i.Notas,N'')<>ISNULL(d.Notas,N'')))
       OR (d.IdPedidoDetalle IS NULL AND EXISTS(SELECT 1 FROM coc.PedidoDetalle anterior WHERE anterior.IdPedido=i.IdPedido
            AND NOT EXISTS(SELECT 1 FROM inserted nuevo WHERE nuevo.IdPedidoDetalle=anterior.IdPedidoDetalle))))v;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER hab.trg_Mantenimiento_Notificaciones ON hab.SolicitudMantenimiento AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('MANTENIMIENTO:',i.IdSolicitud,':',CONVERT(VARCHAR(18),i.RowVer,1)),'MANTENIMIENTO',
 IIF(i.Prioridad IN('URGENTE','ALTA'),'IMPORTANTE','MEDIA'),N'Solicitud de mantenimiento',
 CONCAT(i.CodigoSolicitud,N' · ',i.Estado,N' · Prioridad ',i.Prioridad),N'Mantenimiento','mantenimiento','MANTENIMIENTO','MANTENIMIENTO',i.IdSolicitud
 FROM inserted i LEFT JOIN deleted d ON d.IdSolicitud=i.IdSolicitud
 WHERE d.IdSolicitud IS NULL OR i.Estado<>d.Estado OR i.Prioridad<>d.Prioridad OR ISNULL(i.IdTecnico,0)<>ISNULL(d.IdTecnico,0);
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER hab.trg_Habitacion_Notificaciones ON hab.Habitacion AFTER UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('LIMPIEZA:',i.IdHabitacion,':',CONVERT(VARCHAR(18),i.RowVer,1)),'LIMPIEZA','MEDIA',N'Habitación pendiente de limpieza',
 CONCAT(N'Habitación ',i.Codigo),N'Limpieza','limpieza','LIMPIEZA','HABITACION',i.IdHabitacion
 FROM inserted i JOIN deleted d ON d.IdHabitacion=i.IdHabitacion WHERE i.Activa=1 AND i.Estado='LIMPIEZA' AND i.Estado<>d.Estado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER coc.trg_Bar_Notificaciones ON coc.PreparacionBar AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('BAR:',i.IdPedidoDetalle,':',i.Estado),'BAR','MEDIA',N'Preparación de bebidas actualizada',
 CONCAT(N'Línea #',i.IdPedidoDetalle,N' · ',i.Estado),N'Bar','cocteleria','COCTELERIA','BAR',i.IdPedidoDetalle
 FROM inserted i LEFT JOIN deleted d ON d.IdPedidoDetalle=i.IdPedidoDetalle WHERE d.IdPedidoDetalle IS NULL OR i.Estado<>d.Estado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER hab.trg_IncidenteParqueo_Notificaciones ON hab.IncidenteParqueo AFTER INSERT AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PARQUEO:',IdIncidente),'PARQUEO','IMPORTANTE',N'Incidente de parqueo',
 CONCAT(N'Incidente #',IdIncidente,N' · ',Tipo),N'Parqueo','parqueos','PARQUEO','PARQUEO',IdIncidente FROM inserted;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER hab.trg_EstanciaParqueo_Notificaciones ON hab.EstanciaParqueo AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('ESTANCIA_PARQUEO:',i.IdEstancia,':',CONVERT(VARCHAR(18),i.RowVer,1)),'PARQUEO','MEDIA',N'Movimiento de parqueo',
 CONCAT(N'Estancia #',i.IdEstancia,N' · ',IIF(i.FechaSalida IS NULL,N'Ingreso registrado',N'Salida registrada')),
 N'Parqueo','parqueos','PARQUEO','ESTANCIA_PARQUEO',i.IdEstancia
 FROM inserted i LEFT JOIN deleted d ON d.IdEstancia=i.IdEstancia WHERE d.IdEstancia IS NULL OR (d.FechaSalida IS NULL AND i.FechaSalida IS NOT NULL);
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER hab.trg_Limpieza_Notificaciones ON hab.Limpieza AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,IdDestinatario,Origen,IdOrigen)
 SELECT CONCAT('TAREA_LIMPIEZA:',i.IdLimpieza,':',i.Estado),'LIMPIEZA','MEDIA',N'Tarea de limpieza actualizada',
 CONCAT(N'Tarea #',i.IdLimpieza,N' · ',i.Estado),N'Limpieza','limpieza','LIMPIEZA',i.IdEmpleado,'LIMPIEZA',i.IdLimpieza
 FROM inserted i LEFT JOIN deleted d ON d.IdLimpieza=i.IdLimpieza
 WHERE (d.IdLimpieza IS NULL OR i.Estado<>d.Estado) AND EXISTS(SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario=i.IdEmpleado);
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER fac.trg_Factura_Notificaciones ON fac.Factura AFTER UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('FACTURA_RECHAZADA:',i.IdFactura),'FINANCIERA','IMPORTANTE',N'Revisar comprobante simulado',
 CONCAT(N'Comprobante #',i.IdFactura,N' rechazado por validación interna. Sin respuesta oficial de Hacienda.'),
 N'Contabilidad','facturacion','FACTURACION','FACTURA',i.IdFactura
 FROM inserted i JOIN deleted d ON d.IdFactura=i.IdFactura
 WHERE i.EstadoHacienda='RECHAZADA' AND ISNULL(d.EstadoHacienda,'')<>'RECHAZADA'
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WITH(UPDLOCK,HOLDLOCK) WHERE n.ClaveEvento=CONCAT('FACTURA_RECHAZADA:',i.IdFactura));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Devolucion_Notificaciones ON res.DevolucionCancelacion AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('DEVOLUCION:',i.IdDevolucion,':',i.Estado,':',CONVERT(VARCHAR(36),NEWID())),'FINANCIERA',
 IIF(i.Estado IN('PENDIENTE','FALLIDA'),'IMPORTANTE','NO_IMPORTANTE'),N'Devolución de cancelación actualizada',
 CONCAT(N'Devolución #',i.IdDevolucion,N' · ',i.Estado,N'. Registro financiero interno; no implica una transferencia bancaria.'),
 N'Contabilidad','pagos','FACTURACION','DEVOLUCION',i.IdDevolucion
 FROM inserted i LEFT JOIN deleted d ON d.IdDevolucion=i.IdDevolucion WHERE d.IdDevolucion IS NULL OR i.Estado<>d.Estado;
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
 N'Recepción','recepcion','RECEPCION',DATEADD(HOUR,6+v.Hora,CONVERT(DATETIME2(0),r.FechaEntrada)),'LLEGADA',r.IdReserva
 FROM res.Reserva r CROSS APPLY(VALUES('LLEGADA','MEDIA',N'Llegada prevista',0),('LLEGADA_ATRASADA','IMPORTANTE',N'Llegada pendiente después de la hora prevista',@hora+1))v(Tipo,Prioridad,Titulo,Hora)
 WHERE r.Estado IN('PENDIENTE','CONFIRMADA') AND r.FechaEntrada>=CONVERT(DATE,DATEADD(HOUR,-6,@ahora)) AND r.FechaEntrada<=DATEADD(DAY,30,CONVERT(DATE,DATEADD(HOUR,-6,@ahora)))
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':',v.Tipo));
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
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(16,N'Centro persistente de notificaciones, calendario y recordatorios');
COMMIT;
PRINT N'016 aplicada.';
GO
SET NOEXEC OFF;
GO
