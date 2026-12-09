/* Verificación de 012 (solo lectura: no modifica nada). Se puede ejecutar antes y después de aplicar 012.
   Cada fila dice OK o FALTA; "Datos conservados" muestra los conteos para compararlos con los de antes. */
SET NOCOUNT ON;
SELECT 'Versión 12 registrada' AS Comprobacion,
       IIF(EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12), 'OK', 'FALTA') AS Resultado
UNION ALL
SELECT CONCAT('Objeto ', v.Nombre), IIF(OBJECT_ID(v.Nombre) IS NOT NULL, 'OK', 'FALTA')
FROM (VALUES ('adm.SolicitudAprobacion'), ('adm.InformacionHotel'), ('adm.HorarioServicio'), ('adm.PreferenciaNotificacion'),
             ('hab.EspacioParqueo'), ('hab.EstanciaParqueo'), ('hab.IncidenteParqueo'), ('hab.Limpieza'),
             ('hab.SolicitudMantenimiento'), ('hab.NotaMantenimiento'), ('coc.PreparacionBar'),
             ('res.Cotizacion'), ('res.CotizacionHabitacion'), ('res.CotizacionServicio'),
             ('adm.sp_ResolverSolicitud'), ('hab.sp_RegistrarEntradaParqueo'), ('hab.sp_IniciarLimpieza'),
             ('hab.sp_ReportarMantenimiento'), ('coc.sp_IniciarPreparacionBar'), ('res.sp_GuardarCotizacion'),
             ('res.sp_ConvertirCotizacion'), ('adm.sp_ActualizarParametro'),
             ('rh.trg_Empleado_Salario'),
             ('adm.trg_SolicitudAprobacion_Control'), ('dbo.trg_ColaCorreo_Preferencias')) v(Nombre)
UNION ALL
SELECT 'Columnas nuevas (Pedido.Destino, CategoriaMenu.Area, Parametro.Sensible)',
       IIF(COL_LENGTH('coc.Pedido', 'Destino') IS NOT NULL AND COL_LENGTH('coc.CategoriaMenu', 'Area') IS NOT NULL
           AND COL_LENGTH('dbo.Parametro', 'Sensible') IS NOT NULL, 'OK', 'FALTA')
UNION ALL
SELECT 'Parámetros nuevos en procedimientos ampliados',
       IIF(EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('coc.sp_CrearPedido') AND name = '@SoloBar')
           AND EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('res.sp_CancelarReserva') AND name = '@IdSolicitudAprobacion'),
           'OK', 'FALTA')
UNION ALL
SELECT 'Módulos nuevos (7)', IIF((SELECT COUNT(*) FROM seg.Modulo WHERE Codigo IN
       ('PARQUEO','LIMPIEZA','MANTENIMIENTO','COCTELERIA','APROBACIONES','CONFIGURACION','COTIZACIONES')) = 7, 'OK', 'FALTA')
UNION ALL
SELECT 'Roles nuevos (4)', IIF((SELECT COUNT(*) FROM seg.Rol WHERE Codigo IN ('PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')) = 4, 'OK', 'FALTA')
UNION ALL
SELECT 'rol_api puede ejecutar adm', IIF(DATABASE_PRINCIPAL_ID('rol_api') IS NULL OR EXISTS (
       SELECT 1 FROM sys.database_permissions WHERE grantee_principal_id = DATABASE_PRINCIPAL_ID('rol_api')
       AND class_desc = 'SCHEMA' AND major_id = SCHEMA_ID('adm') AND permission_name = 'EXECUTE' AND state = 'G'), 'OK', 'FALTA');

SELECT 'Datos conservados' AS Seccion,
       (SELECT COUNT(*) FROM hab.Habitacion) AS Habitaciones, (SELECT COUNT(*) FROM res.Reserva) AS Reservas,
       (SELECT COUNT(*) FROM res.Pago) AS Pagos, (SELECT COUNT(*) FROM fac.Factura) AS Facturas,
       (SELECT COUNT(*) FROM rh.Empleado) AS Empleados, (SELECT COUNT(*) FROM seg.Usuario) AS Usuarios,
       (SELECT COUNT(*) FROM coc.Pedido) AS Pedidos;
SELECT Version, Nombre, FechaAplicacion FROM dbo.VersionEsquema ORDER BY Version;
