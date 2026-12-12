/* 017 — Entrega de avisos y aceptación atómica de Cocina. SOLO preparación local.
   Requiere 016. sqlcmd -b -I -f 65001; misma conexión; recuperación verificada.
   No reasigna pedidos anteriores ni cambia estados, importes, usuarios o permisos. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON;
SET ANSI_PADDING ON; SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51700,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51701,N'Falta el historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=17) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=16) THROW 51702,N'Aplique primero 016.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51703,N'Otra actualización está en curso.',1;
CREATE TABLE coc.AceptacionPedido(
 IdPedido INT NOT NULL CONSTRAINT PK_AceptacionPedido PRIMARY KEY CONSTRAINT FK_AceptacionPedido_Pedido REFERENCES coc.Pedido(IdPedido),
 IdUsuario INT NOT NULL CONSTRAINT FK_AceptacionPedido_Usuario REFERENCES seg.Usuario(IdUsuario),
 FechaAceptacionUtc DATETIME2(0) NOT NULL CONSTRAINT DF_AceptacionPedido_Fecha DEFAULT SYSUTCDATETIME());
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
CREATE OR ALTER PROCEDURE adm.sp_EstadoEntregaNotificaciones @IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM seg.Usuario WHERE IdUsuario=@IdUsuario AND DebeCambiarPassword=1)
 THROW 50100,N'Complete el cambio de contraseña antes de recibir avisos.',1;
 EXEC adm.sp_ResumenNotificaciones @IdUsuario;
 -- Solo una huella, sin datos de pedidos ajenos. Cambiar lectura no cambia la lista de pendientes de Cocina.
 SELECT CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',ISNULL(STRING_AGG(CONVERT(VARCHAR(MAX),CONCAT(p.IdPedido,':',CONVERT(VARCHAR(18),p.RowVer,1))),';')
 WITHIN GROUP(ORDER BY p.IdPedido),'')),2) RevisionCocina
 FROM coc.Pedido p WHERE p.Estado NOT IN('ENTREGADO','CANCELADO')
 AND (seg.fn_TienePermiso(@IdUsuario,'COCINA','V')=1 OR seg.fn_TienePermiso(@IdUsuario,'SERVICIO_HABITACION','V')=1);
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Los pedidos solo de Bar avanzan desde procedimientos autorizados de 012.
-- Mantener ese flujo sin sobrescribir al cocinero que pudo aceptar primero el mismo pedido.
CREATE OR ALTER PROCEDURE coc.sp_AvanzarPedidoBar @IdPedido INT,@Hasta VARCHAR(15),@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @Actual VARCHAR(15)=(SELECT Estado FROM coc.Pedido WHERE IdPedido=@IdPedido);
 IF @Actual='PENDIENTE'
 BEGIN
  UPDATE coc.Pedido SET Estado='CONFIRMADO',FechaConfirmado=SYSDATETIME(),IdUsuarioCocina=COALESCE(IdUsuarioCocina,@IdUsuario)
  WHERE IdPedido=@IdPedido AND Estado='PENDIENTE';
  SET @Actual='CONFIRMADO';
 END;
 IF @Actual='CONFIRMADO'
 BEGIN
  UPDATE coc.Pedido SET Estado='EN_PREPARACION',FechaPreparacion=SYSDATETIME(),IdUsuarioCocina=COALESCE(IdUsuarioCocina,@IdUsuario)
  WHERE IdPedido=@IdPedido AND Estado='CONFIRMADO';
  SET @Actual='EN_PREPARACION';
 END;
 IF @Hasta='EMPAQUETADO' AND @Actual='EN_PREPARACION'
  UPDATE coc.Pedido SET Estado='EMPAQUETADO',FechaEmpaquetado=SYSDATETIME(),IdUsuarioCocina=COALESCE(IdUsuarioCocina,@IdUsuario)
  WHERE IdPedido=@IdPedido AND Estado='EN_PREPARACION';
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- El rol técnico conserva el acceso por procedimientos, no puede reasignar el registro de aceptación.
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL DENY INSERT,UPDATE,DELETE ON coc.AceptacionPedido TO rol_api;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(17,N'Entrega de avisos y aceptación atómica de pedidos de Cocina');
COMMIT;
GO
SET NOEXEC OFF;
GO
