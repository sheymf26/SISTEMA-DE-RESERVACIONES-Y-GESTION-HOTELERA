-- SOLO lectura. Correrlo antes y después de 020. No ejecuta migraciones ni modifica datos.
SET NOCOUNT ON;
SELECT Version, Nombre FROM dbo.VersionEsquema WHERE Version IN (19, 20) ORDER BY Version;
-- Objetos nuevos o redefinidos por 020 (Definicion020 = OK si ya tiene el cambio)
SELECT v.Nombre, IIF(OBJECT_ID(v.Nombre) IS NULL, 'FALTA', 'OK') Existe,
       -- Las tres rutinas siguientes no incluyen el comentario 020 ni fn_Colones.
       -- Se comprueban sus instrucciones propias para evitar falsos ANTERIOR.
       IIF((v.Nombre = 'fac.sp_AsignarMedioPago'
            AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%UPDATE f SET MedioPago = m.Codigo%'
            AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%p.TipoMovimiento <> ''REEMBOLSO''%')
           OR (v.Nombre = 'res.sp_VerificarEsquemaAplicacion'
               AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%Version=@VersionRequerida%'
               AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%Version<@VersionRequerida%')
           OR (v.Nombre = 'adm.sp_ExigirSinSolicitudPendiente'
               AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%THROW 50269%'
               AND OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%adm.SolicitudAprobacion%')
           OR OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%020%' OR OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%fn_Colones%'
           OR OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%RESERVA_NO_SHOW%'
           OR OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE '%''N2'', ''es-CR''%'
           OR OBJECT_DEFINITION(OBJECT_ID(v.Nombre)) LIKE N'%[%][%] de penalización%', 'OK', 'ANTERIOR') Definicion020
FROM (VALUES ('dbo.fn_Colones'), ('fac.sp_AsignarMedioPago'), ('res.sp_VerificarEsquemaAplicacion'), ('res.sp_CrearReserva'),
             ('fac.sp_GenerarFacturaEstadia'), ('hab.sp_CheckOut'), ('hab.sp_RegistrarEntradaParqueo'),
             ('hab.sp_AsignarTecnicoMantenimiento'), ('fac.sp_FacturarPenalizacion'), ('res.sp_RegistrarNoShow'),
             ('adm.sp_GuardarPreferenciaNotificacion'), ('adm.sp_ListarPreferenciasNotificacion'), ('coc.sp_CancelarPedido'),
             ('coc.sp_CambiarEstadoPedido'), ('coc.sp_MarcarListoBar'), ('rh.trg_RegistroHoras_Control'),
             ('res.sp_SolicitarCancelacionExcepcional'), ('res.trg_Pago_Procesar'), ('res.sp_CancelarReserva'),
             ('res.sp_CambiarHabitacion'), ('res.sp_MantenimientoReservas'), ('fac.trg_Factura_Control'),
             ('fac.sp_RegistrarEstadoHacienda'), ('res.trg_Reserva_Notificaciones'), ('coc.trg_Pedido_Notificaciones'),
             ('adm.sp_ExigirSinSolicitudPendiente'), ('coc.sp_SolicitarCambioPrecio'), ('hab.sp_SolicitarCambioTarifa'),
             ('rh.sp_SolicitarCambioSalario'), ('adm.sp_ActualizarParametro'), ('rh.trg_Empleado_Validar'),
             ('res.sp_SolicitarDescuentoExtraordinario'), ('res.sp_SolicitarDevolucionExcepcional')) v(Nombre);
-- El mesero puede registrar pedidos
SELECT r.Codigo Rol, m.Codigo Modulo, rm.PuedeCrear FROM seg.RolModulo rm JOIN seg.Rol r ON r.IdRol = rm.IdRol
JOIN seg.Modulo m ON m.IdModulo = rm.IdModulo WHERE r.Codigo = 'MESERO' AND m.Codigo = 'SERVICIO_HABITACION';
-- Tipos de correo nuevos permitidos
SELECT name, IIF(definition LIKE '%RESERVA_NO_SHOW%', 'OK', 'FALTA') NoShow,
       IIF(name = 'CK_PreferenciaNotificacion_Tipo' OR definition LIKE '%FACTURA_HACIENDA%', 'OK', 'FALTA') Hacienda,
       IIF(is_not_trusted = 0 AND is_disabled = 0, 'OK', 'NO_CONFIABLE') Estado
FROM sys.check_constraints WHERE name IN ('CK_ColaCorreo_Tipo', 'CK_PreferenciaNotificacion_Tipo');
-- Líneas de factura: el esquema heredado no permitía el cargo por servicio de los pedidos
SELECT name, IIF(definition LIKE '%CARGO_SERVICIO%', 'OK', 'FALTA') CargoServicio,
       IIF(is_not_trusted = 0 AND is_disabled = 0, 'OK', 'NO_CONFIABLE') Estado
FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('fac.FacturaDetalle') AND name = 'CK_FD_Tipo';
SELECT COUNT(*) PuestoJefeGeneral FROM rh.Puesto WHERE Nombre = 'Jefe General';
-- La sonda de salud: debe devolver la versión pedida
EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida = 20;
-- Conteos que 020 no debe cambiar
SELECT (SELECT COUNT(*) FROM hab.Habitacion) Habitaciones, (SELECT COUNT(*) FROM res.Reserva) Reservas,
       (SELECT COUNT(*) FROM res.Pago) Pagos, (SELECT COUNT(*) FROM fac.Factura) Comprobantes, (SELECT COUNT(*) FROM seg.Usuario) Usuarios;
