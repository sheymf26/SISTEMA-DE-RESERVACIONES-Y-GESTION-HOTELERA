/* Pruebas funcionales de la migración 012. SOLO para una copia de desarrollo desechable (crea empleados,
   reservaciones y pedidos sintéticos). Se niega a correr en HotelDB y en Azure.
   Uso: aplicar 012 sobre una copia restaurada (p. ej. HotelDB_Dev012) y ejecutar este archivo; el último
   SELECT muestra cada prueba con OK o FALLO. */
SET NOCOUNT ON;
IF DB_NAME() NOT LIKE N'HotelDB[_]Dev%' OR SERVERPROPERTY('EngineEdition') = 5
    THROW 50000, N'Estas pruebas solo corren en una copia local HotelDB_Dev*.', 1;
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12) THROW 50000, N'Aplique 012 primero.', 1;
IF OBJECT_ID('tempdb..#R') IS NOT NULL DROP TABLE #R;
CREATE TABLE #R (N INT IDENTITY, Prueba NVARCHAR(200), Resultado VARCHAR(5), Detalle NVARCHAR(400));
GO
-- Ejecuta @Sql como @Usuario (igual que el interceptor de la API) y compara el error esperado (NULL = sin error)
CREATE OR ALTER PROCEDURE #Espera @Prueba NVARCHAR(200), @Usuario INT, @Error INT, @Sql NVARCHAR(MAX)
AS
BEGIN
    EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Usuario;
    BEGIN TRY
        EXEC sys.sp_executesql @Sql;
        INSERT #R(Prueba, Resultado, Detalle) VALUES (@Prueba, IIF(@Error IS NULL, 'OK', 'FALLO'), IIF(@Error IS NULL, '', 'No lanzó el error esperado'));
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK;
        INSERT #R(Prueba, Resultado, Detalle)
        VALUES (@Prueba, IIF(ERROR_NUMBER() = @Error, 'OK', 'FALLO'), CONCAT(ERROR_NUMBER(), ' ', ERROR_MESSAGE()));
    END CATCH
END
GO
CREATE OR ALTER PROCEDURE #Verifica @Prueba NVARCHAR(200), @Condicion BIT, @Detalle NVARCHAR(400) = NULL
AS INSERT #R(Prueba, Resultado, Detalle) VALUES (@Prueba, IIF(@Condicion = 1, 'OK', 'FALLO'), ISNULL(@Detalle, ''));
GO
/* ---------- Preparación: empleados de los roles nuevos, reservaciones y estadía activa ---------- */
DECLARE @Jefe INT = (SELECT TOP 1 u.IdUsuario FROM seg.Usuario u JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario
                     JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE r.Codigo = 'JEFE');
DECLARE @Id INT, @i INT = 1, @Rol VARCHAR(30), @Puesto INT, @Ced VARCHAR(9);
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Jefe;
WHILE @i <= 4
BEGIN
    SELECT @Rol = CHOOSE(@i, 'PARQUEO', 'CAMARISTA', 'MANTENIMIENTO', 'BARTENDER'),
           @Ced = CONCAT('70000000', @i);
    SELECT @Puesto = IdPuesto FROM rh.Puesto p JOIN seg.Rol r ON r.IdRol = p.IdRol WHERE r.Codigo = @Rol;
    IF NOT EXISTS (SELECT 1 FROM dbo.Persona WHERE Identificacion = @Ced)
    BEGIN
        DECLARE @Correo VARCHAR(150) = CONCAT(LOWER(@Rol), '.prueba@hotel.test');
        EXEC rh.sp_RegistrarEmpleado 'CEDULA', @Ced, 'Prueba', @Rol, @Correo, NULL, @Puesto, 'MENSUAL', 400000, NULL,
                                     '2026-12-01', @Jefe, @Id OUTPUT;
    END
    ELSE SELECT @Id = IdPersona FROM dbo.Persona WHERE Identificacion = @Ced;
    IF NOT EXISTS (SELECT 1 FROM seg.Usuario WHERE IdUsuario = @Id)
    BEGIN
        DECLARE @Nom VARCHAR(50) = CONCAT('prueba.', LOWER(@Rol));
        -- Hash con el formato aceptado pero inservible: estas cuentas no pueden iniciar sesión
        DECLARE @Hash VARCHAR(255) = CONCAT('AQAAAA', REPLICATE('0', 60));
        EXEC seg.sp_CrearUsuario @Id, @Nom, @Hash, @Rol, @Jefe, @Id OUTPUT;
    END
    SET @i += 1;
END
GO
IF OBJECT_ID('tempdb..#V') IS NOT NULL DROP TABLE #V;
CREATE TABLE #V (Clave VARCHAR(30) PRIMARY KEY, Valor INT);
INSERT #V SELECT r.Codigo, MIN(ur.IdUsuario) FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
WHERE r.Codigo IN ('JEFE','ADMIN','RECEPCIONISTA','COCINERO','MESERO','CONTADOR','CLIENTE','PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')
GROUP BY r.Codigo;
GO
/* ---------- Reservaciones: R1 en estadía (hoy), R2 confirmada futura, R3 confirmada para mañana ---------- */
DECLARE @Rec INT = (SELECT Valor FROM #V WHERE Clave = 'RECEPCIONISTA'), @Cli INT = (SELECT Valor FROM #V WHERE Clave = 'CLIENTE'),
        @Hoy DATE = CAST(SYSDATETIME() AS DATE), @R INT, @Total DECIMAL(12,2), @n INT = 1, @Desde DATE, @Hasta DATE, @R1 INT;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Rec;
WHILE @n <= 3
BEGIN
    SELECT @Desde = CHOOSE(@n, @Hoy, DATEADD(DAY, 20, @Hoy), DATEADD(DAY, 1, @Hoy)),
           @Hasta = CHOOSE(@n, DATEADD(DAY, 3, @Hoy), DATEADD(DAY, 22, @Hoy), DATEADD(DAY, 2, @Hoy));
    EXEC res.sp_CrearReserva @IdCliente = @Cli, @FechaEntrada = @Desde, @FechaSalida = @Hasta, @Canal = 'RECEPCION',
                             @Habitaciones = '[{"IdHabitacion":null,"IdTipoHabitacion":2,"Adultos":2,"Ninos":0}]',
                             @IdUsuario = @Rec, @IdReserva = @R OUTPUT;
    SELECT @Total = Total FROM res.Reserva WHERE IdReserva = @R;
    EXEC res.sp_RegistrarPago @R, 'ANTICIPO', 'SINPE', @Total, NULL, @Rec;
    INSERT #V VALUES (CONCAT('R', @n), @R);
    SET @n += 1;
END
SET @R1 = (SELECT Valor FROM #V WHERE Clave = 'R1');
EXEC hab.sp_CheckIn @IdReserva = @R1, @IdUsuario = @Rec;
INSERT #V SELECT 'LINEA_R1', IdReservaHabitacion FROM res.ReservaHabitacion WHERE IdReserva = @R1;
DECLARE @ok BIT = (SELECT IIF(COUNT(*) = 3, 1, 0) FROM res.Reserva r JOIN #V v ON v.Valor = r.IdReserva AND v.Clave IN ('R1','R2','R3')
                   WHERE (v.Clave = 'R1' AND r.Estado = 'CHECKIN') OR (v.Clave <> 'R1' AND r.Estado = 'CONFIRMADA'));
EXEC #Verifica 'Preparación: R1 en estadía y R2/R3 confirmadas', @ok;
GO
/* ---------- 1. PARQUEO ---------- */
DECLARE @Adm INT = (SELECT Valor FROM #V WHERE Clave = 'ADMIN'), @Par INT = (SELECT Valor FROM #V WHERE Clave = 'PARQUEO'),
        @Cam INT = (SELECT Valor FROM #V WHERE Clave = 'CAMARISTA'),
        @R1 INT = (SELECT Valor FROM #V WHERE Clave = 'R1'), @R2 INT = (SELECT Valor FROM #V WHERE Clave = 'R2'),
        @s NVARCHAR(MAX), @ok BIT;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_GuardarEspacioParqueo @Codigo = ''P-99'', @IdUsuario = ', @Par, N', @IdEspacioGuardado = @x OUTPUT;');
EXEC #Espera 'Parqueo: el encargado no puede crear espacios (PARQUEO:A)', @Par, 50100, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_GuardarEspacioParqueo @Codigo = ''p-01'', @Zona = ''Sótano'', @IdUsuario = ', @Adm, N', @IdEspacioGuardado = @x OUTPUT;
                  EXEC hab.sp_GuardarEspacioParqueo @Codigo = ''P-02'', @IdUsuario = ', @Adm, N', @IdEspacioGuardado = @x OUTPUT;
                  EXEC hab.sp_GuardarEspacioParqueo @Codigo = ''M-01'', @Tipo = ''MOTOCICLETA'', @IdUsuario = ', @Adm, N', @IdEspacioGuardado = @x OUTPUT;');
EXEC #Espera 'Parqueo: el administrador crea 3 espacios', @Adm, NULL, @s;
DECLARE @E1 INT = (SELECT IdEspacio FROM hab.EspacioParqueo WHERE Codigo = 'P-01'), @E2 INT = (SELECT IdEspacio FROM hab.EspacioParqueo WHERE Codigo = 'P-02'),
        @EM INT = (SELECT IdEspacio FROM hab.EspacioParqueo WHERE Codigo = 'M-01');
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_RegistrarEntradaParqueo ', @E1, ', ', @R1, ', ''bcd-123'', ''AUTOMOVIL'', ''Rayón en la puerta'', ', @Par, ', @x OUTPUT;');
EXEC #Espera 'Parqueo: registra el vehículo de un huésped en estadía', @Par, NULL, @s;
SET @ok = (SELECT IIF(COUNT(*) = 1, 1, 0) FROM hab.EstanciaParqueo WHERE Placa = 'BCD123' AND FechaSalida IS NULL AND IdEspacio = @E1);
EXEC #Verifica 'Parqueo: placa normalizada, hora de entrada automática y espacio ocupado', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_RegistrarEntradaParqueo ', @E1, ', ', @R2, ', ''XYZ999'', ''AUTOMOVIL'', NULL, ', @Par, ', @x OUTPUT;');
EXEC #Espera 'Parqueo: no asigna un espacio ocupado', @Par, 50201, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_RegistrarEntradaParqueo ', @E2, ', ', @R2, ', ''BCD 123'', ''AUTOMOVIL'', NULL, ', @Par, ', @x OUTPUT;');
EXEC #Espera 'Parqueo: no registra dos veces el mismo vehículo', @Par, 50204, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_RegistrarEntradaParqueo ', @EM, ', ', @R2, ', ''XYZ999'', ''AUTOMOVIL'', NULL, ', @Par, ', @x OUTPUT;');
EXEC #Espera 'Parqueo: espacio de moto rechaza un automóvil', @Par, 50208, @s;
DECLARE @Est INT = (SELECT IdEstancia FROM hab.EstanciaParqueo WHERE Placa = 'BCD123' AND FechaSalida IS NULL);
SET @s = CONCAT(N'EXEC hab.sp_ReasignarEspacioParqueo ', @Est, ', ', @E2, ', ', @Par, ';');
EXEC #Espera 'Parqueo: reasigna el vehículo a otro espacio libre', @Par, NULL, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_ReportarIncidenteParqueo @IdEstancia = ', @Est, ', @Tipo = ''DANO'', @Descripcion = ''Golpe leve en el parachoques'', @IdUsuario = ', @Par, ', @IdIncidente = @x OUTPUT;');
EXEC #Espera 'Parqueo: reporta un incidente', @Par, NULL, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_GuardarEspacioParqueo @IdEspacio = ', @E2, ', @Codigo = ''P-02'', @Activo = 0, @IdUsuario = ', @Adm, N', @IdEspacioGuardado = @x OUTPUT;');
EXEC #Espera 'Parqueo: no desactiva un espacio ocupado', @Adm, 50203, @s;
SET @ok = (SELECT IIF(COUNT(*) = 3 AND SUM(IIF(x.IdEstancia IS NULL, 0, 1)) = 1, 1, 0)
           FROM hab.EspacioParqueo e LEFT JOIN hab.EstanciaParqueo x ON x.IdEspacio = e.IdEspacio AND x.FechaSalida IS NULL);
EXEC #Verifica 'Parqueo: 3 espacios, 1 ocupado, 2 disponibles', @ok;
SET @s = CONCAT(N'EXEC hab.sp_RegistrarSalidaParqueo ', @Est, ', ''Sale sin novedad'', ', @Par, ';');
EXEC #Espera 'Parqueo: registra la salida', @Par, NULL, @s;
EXEC #Espera 'Parqueo: no registra dos veces la salida', @Par, 50206, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_RegistrarEntradaParqueo ', @E2, ', ', @R2, ', ''XYZ999'', ''AUTOMOVIL'', NULL, ', @Par, ', @x OUTPUT;');
EXEC #Espera 'Parqueo: el espacio liberado se vuelve a asignar', @Par, NULL, @s;
SET @s = CONCAT(N'EXEC hab.sp_PanelParqueo ', @Par, '; EXEC hab.sp_ListarEspaciosParqueo ', @Par, '; EXEC hab.sp_HistorialParqueo @IdUsuario = ', @Par,
                '; EXEC hab.sp_ListarIncidentesParqueo @IdUsuario = ', @Par, '; EXEC hab.sp_BuscarReservasParqueo ', @Par, ', ''RES'';');
EXEC #Espera 'Parqueo: consultas (panel, espacios, historial, incidentes, búsqueda)', @Par, NULL, @s;
SET @s = CONCAT(N'EXEC hab.sp_PanelParqueo ', @Cam, ';');
EXEC #Espera 'Parqueo: una camarista no ve el módulo', @Cam, 50100, @s;
GO
/* ---------- 2. LIMPIEZA Y MANTENIMIENTO ---------- */
DECLARE @Adm INT = (SELECT Valor FROM #V WHERE Clave = 'ADMIN'), @Cam INT = (SELECT Valor FROM #V WHERE Clave = 'CAMARISTA'),
        @Tec INT = (SELECT Valor FROM #V WHERE Clave = 'MANTENIMIENTO'), @Rec INT = (SELECT Valor FROM #V WHERE Clave = 'RECEPCIONISTA'),
        @H1 INT, @H2 INT, @s NVARCHAR(MAX), @Sol INT, @ok BIT;
SELECT TOP 1 @H1 = IdHabitacion FROM hab.Habitacion h WHERE Estado = 'DISPONIBLE' AND Activa = 1
   AND NOT EXISTS (SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'ACTIVA') ORDER BY IdHabitacion DESC;
SELECT TOP 1 @H2 = IdHabitacion FROM hab.Habitacion h WHERE Estado = 'DISPONIBLE' AND Activa = 1 AND IdHabitacion <> @H1
   AND NOT EXISTS (SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'ACTIVA') ORDER BY IdHabitacion DESC;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Adm;
EXEC hab.sp_CambiarEstadoHabitacion @H1, 'LIMPIEZA', @Adm;     -- como si viniera de un check-out
SET @s = CONCAT(N'EXEC hab.sp_IniciarLimpieza ', @H1, ', ', @Cam, ';');
EXEC #Espera 'Limpieza: la camarista inicia la limpieza', @Cam, NULL, @s;
EXEC #Espera 'Limpieza: no se inicia dos veces la misma habitación', @Cam, 50223, @s;
SET @s = CONCAT(N'EXEC hab.sp_IniciarLimpieza ', @H2, ', ', @Cam, ';');
EXEC #Espera 'Limpieza: no inicia una habitación que no está pendiente', @Cam, 50221, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_ReportarMantenimiento @IdHabitacion = ', @H1,
                ', @Descripcion = ''Fuga en el lavamanos'', @Prioridad = ''ALTA'', @IdUsuario = ', @Cam, ', @IdSolicitud = @x OUTPUT;');
EXEC #Espera 'Mantenimiento: la camarista reporta un daño durante la limpieza', @Cam, NULL, @s;
SET @s = CONCAT(N'EXEC hab.sp_PanelLimpieza ', @Cam, '; EXEC hab.sp_ListarLimpieza @IdUsuario = ', @Cam, '; EXEC hab.sp_HistorialLimpieza ', @H1, ', ', @Cam, ';');
EXEC #Espera 'Limpieza: consultas (panel, lista, historial)', @Cam, NULL, @s;
SET @s = CONCAT(N'EXEC hab.sp_FinalizarLimpieza ', @H1, ', ''Lista'', ', @Cam, ';');
EXEC #Espera 'Limpieza: finaliza la limpieza', @Cam, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'MANTENIMIENTO', 1, 0) FROM hab.Habitacion WHERE IdHabitacion = @H1);
EXEC #Verifica 'Limpieza: con un daño abierto queda en MANTENIMIENTO, no DISPONIBLE', @ok;
SET @ok = (SELECT IIF(COUNT(*) = 1, 1, 0) FROM hab.Limpieza WHERE IdHabitacion = @H1 AND IdEmpleado = @Cam AND Estado = 'FINALIZADA');
EXEC #Verifica 'Limpieza: queda registrado quién limpió', @ok;
SELECT @Sol = MAX(IdSolicitud) FROM hab.SolicitudMantenimiento WHERE IdHabitacion = @H1;
SET @s = CONCAT(N'EXEC hab.sp_IniciarReparacion ', @Sol, ', ', @Cam, ';');
EXEC #Espera 'Mantenimiento: la camarista no puede iniciar reparaciones', @Cam, 50100, @s;
SET @s = CONCAT(N'EXEC hab.sp_FinalizarReparacion ', @Sol, ', ''Listo'', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: no finaliza una reparación sin iniciarla', @Tec, 50236, @s;
SET @s = CONCAT(N'EXEC hab.sp_IniciarReparacion ', @Sol, ', ', @Tec, '; EXEC hab.sp_RegistrarNotaMantenimiento ', @Sol, ', ''Se cambió el empaque'', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: el técnico inicia y registra observaciones', @Tec, NULL, @s;
SET @ok = (SELECT IIF(IdTecnico = @Tec AND Estado = 'EN_PROCESO', 1, 0) FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @Sol);
EXEC #Verifica 'Mantenimiento: el técnico queda asignado al iniciar', @ok;
SET @s = CONCAT(N'EXEC hab.sp_IniciarReparacion ', @Sol, ', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: no inicia dos veces', @Tec, 50236, @s;
SET @s = CONCAT(N'EXEC hab.sp_FinalizarReparacion ', @Sol, ', ''Se reparó la fuga'', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: finaliza la reparación', @Tec, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'DISPONIBLE', 1, 0) FROM hab.Habitacion WHERE IdHabitacion = @H1);
EXEC #Verifica 'Mantenimiento: sin solicitudes abiertas vuelve a DISPONIBLE', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_ReportarMantenimiento @IdHabitacion = ', @H2,
                ', @Descripcion = ''Sin aire acondicionado'', @Prioridad = ''URGENTE'', @FueraDeServicio = 1, @IdUsuario = ', @Rec, ', @IdSolicitud = @x OUTPUT;');
EXEC #Espera 'Mantenimiento: recepción reporta y saca de servicio una habitación', @Rec, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'FUERA_SERVICIO', 1, 0) FROM hab.Habitacion WHERE IdHabitacion = @H2);
EXEC #Verifica 'Mantenimiento: la habitación queda FUERA_SERVICIO', @ok;
SET @ok = IIF(res.fn_HabitacionDisponible(@H2, DATEADD(DAY, 30, CAST(SYSDATETIME() AS DATE)), DATEADD(DAY, 31, CAST(SYSDATETIME() AS DATE)), NULL) = 0, 1, 0);
EXEC #Verifica 'Mantenimiento: fuera de servicio no se ofrece para reservar', @ok;
SET @s = CONCAT(N'EXEC hab.sp_CambiarEstadoHabitacion ', @H2, ', ''DISPONIBLE'', ', @Rec, ';');
EXEC #Espera 'Mantenimiento: recepción no la devuelve a disponible (HABITACIONES:A)', @Rec, 50100, @s;
SET @s = CONCAT(N'EXEC hab.sp_CambiarEstadoHabitacion ', @H2, ', ''DISPONIBLE'', ', @Adm, ';');
EXEC #Espera 'Mantenimiento: ni el administrador mientras la solicitud siga abierta', @Adm, 50238, @s;
SELECT @Sol = MAX(IdSolicitud) FROM hab.SolicitudMantenimiento WHERE IdHabitacion = @H2;
SET @s = CONCAT(N'EXEC hab.sp_IniciarReparacion ', @Sol, ', ', @Tec, '; EXEC hab.sp_FinalizarReparacion ', @Sol, ', ''Compresor nuevo'', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: repara la habitación fuera de servicio', @Tec, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'FUERA_SERVICIO', 1, 0) FROM hab.Habitacion WHERE IdHabitacion = @H2);
EXEC #Verifica 'Mantenimiento: sigue FUERA_SERVICIO hasta que se autorice', @ok;
SET @s = CONCAT(N'EXEC hab.sp_AutorizarDisponibilidad ', @H2, ', ', @Tec, ';');
EXEC #Espera 'Mantenimiento: el técnico no autoriza la disponibilidad', @Tec, 50100, @s;
SET @s = CONCAT(N'EXEC hab.sp_AutorizarDisponibilidad ', @H2, ', ', @Adm, ';');
EXEC #Espera 'Mantenimiento: el administrador autoriza la disponibilidad', @Adm, NULL, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC hab.sp_ReportarMantenimiento @Ubicacion = ''Piscina'', @Descripcion = ''Bomba con ruido'', @IdSolicitudOrigen = ', @Sol,
                ', @IdUsuario = ', @Tec, ', @IdSolicitud = @x OUTPUT;');
EXEC #Espera 'Mantenimiento: problema adicional ligado a la solicitud anterior', @Tec, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'DISPONIBLE', 1, 0) FROM hab.Habitacion WHERE IdHabitacion = @H2);
EXEC #Verifica 'Mantenimiento: un problema en otra ubicación no cambia la habitación de origen', @ok;
SET @s = CONCAT(N'EXEC hab.sp_PanelMantenimiento ', @Tec, '; EXEC hab.sp_ListarSolicitudesMantenimiento @IdUsuario = ', @Tec,
                ', @Estado = ''PENDIENTE,EN_PROCESO''; EXEC hab.sp_ObtenerSolicitudMantenimiento ', @Sol, ', ', @Tec, '; EXEC hab.sp_ListarTecnicosMantenimiento ', @Tec, ';');
EXEC #Espera 'Mantenimiento: consultas (panel, lista, detalle, técnicos)', @Tec, NULL, @s;
GO
/* ---------- 3. COCTELERÍA ---------- */
DECLARE @Mes INT = (SELECT Valor FROM #V WHERE Clave = 'MESERO'), @Bar INT = (SELECT Valor FROM #V WHERE Clave = 'BARTENDER'),
        @Coc INT = (SELECT Valor FROM #V WHERE Clave = 'COCINERO'), @Adm INT = (SELECT Valor FROM #V WHERE Clave = 'ADMIN'),
        @Lin INT = (SELECT Valor FROM #V WHERE Clave = 'LINEA_R1'), @s NVARCHAR(MAX), @P INT, @D INT, @ok BIT,
        @Jugo INT = (SELECT TOP 1 p.IdProducto FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area = 'BAR'),
        @Plato INT = (SELECT TOP 1 p.IdProducto FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area = 'COCINA' AND p.Stock IS NULL);
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_CrearPedido @IdReservaHabitacion = ', @Lin, ', @Items = ''[{"IdProducto":', @Jugo,
                ',"Cantidad":2}]'', @IdPedido = @x OUTPUT, @Destino = ''RESTAURANTE'', @Ubicacion = ''Mesa 5'', @SoloBar = 1;');
EXEC #Espera 'Coctelería: el mesero registra bebidas para una mesa del restaurante', @Mes, NULL, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_CrearPedido @IdReservaHabitacion = ', @Lin, ', @Items = ''[{"IdProducto":', @Plato,
                ',"Cantidad":1}]'', @IdPedido = @x OUTPUT, @Destino = ''PISCINA'', @Ubicacion = ''Camastro 3'', @SoloBar = 1;');
EXEC #Espera 'Coctelería: no acepta platos de cocina', @Mes, 50250, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_CrearPedido @IdReservaHabitacion = ', @Lin, ', @Items = ''[{"IdProducto":', @Jugo,
                ',"Cantidad":1}]'', @IdPedido = @x OUTPUT, @Destino = ''PISCINA'', @SoloBar = 1;');
EXEC #Espera 'Coctelería: piscina o restaurante exigen el lugar de entrega', @Mes, 50256, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_CrearPedido @IdReservaHabitacion = ', @Lin, ', @Items = ''[{"IdProducto":', @Jugo,
                ',"Cantidad":1},{"IdProducto":', @Plato, ',"Cantidad":1}]'', @IdPedido = @x OUTPUT;');
EXEC #Espera 'Cocina: la llamada actual (sin parámetros nuevos) sigue funcionando', @Coc, NULL, @s;
SELECT @P = MIN(IdPedido) FROM coc.Pedido WHERE Destino = 'RESTAURANTE';
SELECT @D = IdPedidoDetalle FROM coc.PedidoDetalle WHERE IdPedido = @P;
SET @s = CONCAT(N'EXEC coc.sp_IniciarPreparacionBar ', @D, ', ', @Mes, ';');
EXEC #Espera 'Coctelería: el mesero no prepara bebidas', @Mes, 50100, @s;
SET @s = CONCAT(N'EXEC coc.sp_IniciarPreparacionBar ', @D, ', ', @Bar, ';');
EXEC #Espera 'Coctelería: el bartender inicia la preparación', @Bar, NULL, @s;
SET @ok = (SELECT IIF(p.Estado = 'EN_PREPARACION' AND (SELECT COUNT(*) FROM coc.PedidoHistorial h WHERE h.IdPedido = p.IdPedido) = 3, 1, 0)
           FROM coc.Pedido p WHERE p.IdPedido = @P);
EXEC #Verifica 'Coctelería: el pedido solo de bar pasa a EN_PREPARACION con su historial', @ok;
EXEC #Espera 'Coctelería: no inicia dos veces la misma bebida', @Bar, 50253, @s;
SET @s = CONCAT(N'EXEC coc.sp_MarcarListoBar ', @D, ', ', @Bar, ';');
EXEC #Espera 'Coctelería: marca la bebida como lista', @Bar, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'EMPAQUETADO', 1, 0) FROM coc.Pedido WHERE IdPedido = @P);
EXEC #Verifica 'Coctelería: el pedido queda listo para el mesero (EMPAQUETADO)', @ok;
SELECT @P = MAX(IdPedido) FROM coc.Pedido WHERE Destino = 'HABITACION';
SELECT @D = d.IdPedidoDetalle FROM coc.PedidoDetalle d WHERE d.IdPedido = @P AND d.IdProducto = @Jugo;
SET @s = CONCAT(N'EXEC coc.sp_IniciarPreparacionBar ', @D, ', ', @Bar, '; EXEC coc.sp_MarcarListoBar ', @D, ', ', @Bar, ';');
EXEC #Espera 'Coctelería: en un pedido mixto prepara solo su línea', @Bar, NULL, @s;
SET @ok = (SELECT IIF(Estado = 'PENDIENTE', 1, 0) FROM coc.Pedido WHERE IdPedido = @P);
EXEC #Verifica 'Coctelería: el pedido mixto lo sigue manejando la cocina', @ok;
SET @s = CONCAT(N'EXEC coc.sp_PanelBar ', @Mes, '; EXEC coc.sp_ListarBar @IdUsuario = ', @Mes, '; EXEC coc.sp_ListarProductosBar ', @Mes, ';');
EXEC #Espera 'Coctelería: el mesero consulta el estado', @Mes, NULL, @s;
SET @s = CONCAT(N'EXEC coc.sp_ReportarAgotadoBar ', @Plato, ', ', @Bar, ';');
EXEC #Espera 'Coctelería: no reporta agotado un plato de cocina', @Bar, 50258, @s;
SET @s = CONCAT(N'EXEC coc.sp_ReportarAgotadoBar ', @Jugo, ', ', @Bar, ';');
EXEC #Espera 'Coctelería: reporta un producto agotado', @Bar, NULL, @s;
SET @ok = (SELECT IIF(Disponible = 0, 1, 0) FROM coc.ProductoMenu WHERE IdProducto = @Jugo);
EXEC #Verifica 'Coctelería: el producto agotado sale del menú', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_SolicitarCambioPrecio ', @Jugo, ', 9999, NULL, ', @Bar, ', @x OUTPUT;');
EXEC #Espera 'Coctelería: el bartender no puede cambiar precios', @Bar, 50100, @s;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Adm;
UPDATE coc.ProductoMenu SET Disponible = 1 WHERE IdProducto = @Jugo;
GO
/* ---------- 4. APROBACIONES ---------- */
DECLARE @Jefe INT = (SELECT Valor FROM #V WHERE Clave = 'JEFE'), @Adm INT = (SELECT Valor FROM #V WHERE Clave = 'ADMIN'),
        @Rec INT = (SELECT Valor FROM #V WHERE Clave = 'RECEPCIONISTA'), @Cont INT = (SELECT Valor FROM #V WHERE Clave = 'CONTADOR'),
        @Par INT = (SELECT Valor FROM #V WHERE Clave = 'PARQUEO'),
        @R2 INT = (SELECT Valor FROM #V WHERE Clave = 'R2'), @R3 INT = (SELECT Valor FROM #V WHERE Clave = 'R3'),
        @Jugo INT = (SELECT TOP 1 p.IdProducto FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area = 'BAR'),
        @s NVARCHAR(MAX), @Sol INT, @ok BIT, @Precio DECIMAL(12,2), @Salario DECIMAL(12,2);
SELECT @Precio = Precio FROM coc.ProductoMenu WHERE IdProducto = @Jugo;
-- Precio de producto
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Adm;
EXEC coc.sp_SolicitarCambioPrecio @Jugo, 1950, NULL, @Adm, @Sol OUTPUT;     -- 1800 -> 1950 = 8,3 %
SET @ok = IIF(@Sol IS NULL, 1, 0);
EXEC #Verifica 'Aprobaciones: un cambio de precio de hasta 15 % no requiere aprobación', @ok;
SET @s = CONCAT(N'UPDATE coc.ProductoMenu SET Precio = 1950 WHERE IdProducto = ', @Jugo, ';');
EXEC #Espera 'Aprobaciones: y se guarda directamente (EF sigue pudiendo guardar en ProductoMenu)', @Adm, NULL, @s;
EXEC coc.sp_SolicitarCambioPrecio @Jugo, 3000, 'Nuevo proveedor', @Adm, @Sol OUTPUT;
SET @ok = IIF(@Sol IS NOT NULL, 1, 0);
EXEC #Verifica 'Aprobaciones: un cambio de precio mayor a 15 % crea una solicitud', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_SolicitarCambioPrecio ', @Jugo, ', 3100, NULL, ', @Adm, ', @x OUTPUT;');
EXEC #Espera 'Aprobaciones: no permite dos solicitudes pendientes de lo mismo', @Adm, 50266, @s;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''Ok'', ', @Adm, ';');
EXEC #Espera 'Aprobaciones: el administrador no puede aprobar', @Adm, 50100, @s;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, '''', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: aprobar exige un motivo', @Jefe, 50262, @s;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''Precio de mercado'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: el Jefe General aprueba', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(p.Precio = 3000 AND s.Estado = 'APROBADA' AND s.ResueltoPor = @Jefe AND s.FechaResolucion IS NOT NULL
                      AND s.FechaEjecucion IS NOT NULL, 1, 0)
           FROM coc.ProductoMenu p CROSS JOIN adm.SolicitudAprobacion s WHERE p.IdProducto = @Jugo AND s.IdSolicitud = @Sol);
EXEC #Verifica 'Aprobaciones: se aplica el precio y queda quién, cuándo y por qué', @ok;
EXEC #Espera 'Aprobaciones: una solicitud no se resuelve ni ejecuta dos veces', @Jefe, 50261, @s;
SET @s = CONCAT(N'UPDATE adm.SolicitudAprobacion SET MotivoResolucion = ''Otro motivo'' WHERE IdSolicitud = ', @Sol, ';');
EXEC #Espera 'Aprobaciones: el historial no se puede alterar', @Jefe, 50261, @s;
-- Salario
SELECT @Salario = MontoSalario FROM rh.Empleado WHERE IdEmpleado = @Par;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Cont;
EXEC rh.sp_SolicitarCambioSalario @Par, 'MENSUAL', 450000, 'Aumento anual', @Cont, @Sol OUTPUT;
SET @ok = IIF(@Sol IS NOT NULL, 1, 0);
EXEC #Verifica 'Aprobaciones: el contador solicita un cambio de salario', @ok;
SET @s = CONCAT(N'UPDATE rh.Empleado SET MontoSalario = 450000 WHERE IdEmpleado = ', @Par, ';');
EXEC #Espera 'Aprobaciones: el salario no se puede cambiar directamente', @Cont, 50268, @s;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 0, ''Fuera de presupuesto'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: el Jefe General rechaza', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(e.MontoSalario = @Salario AND s.Estado = 'RECHAZADA' AND s.FechaEjecucion IS NULL, 1, 0)
           FROM rh.Empleado e CROSS JOIN adm.SolicitudAprobacion s WHERE e.IdEmpleado = @Par AND s.IdSolicitud = @Sol);
EXEC #Verifica 'Aprobaciones: rechazada, el salario no cambia', @ok;
-- Tarifa de habitación
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Adm;
EXEC hab.sp_SolicitarCambioTarifa 1, 50000, 10000, 'Temporada alta permanente', @Adm, @Sol OUTPUT;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''Aprobado'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: tarifa de habitación > 15 % aprobada por el Jefe General', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(PrecioNoche = 50000, 1, 0) FROM hab.TipoHabitacion WHERE IdTipoHabitacion = 1);
EXEC #Verifica 'Aprobaciones: la tarifa nueva quedó aplicada', @ok;
-- Descuento extraordinario
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Rec;
EXEC res.sp_SolicitarDescuentoExtraordinario @R2, 'PORCENTAJE', 20, 'HOSPEDAJE', 'Cliente corporativo', @Rec, @Sol OUTPUT;
SET @ok = (SELECT IIF(IdDescuento IS NULL AND MontoDescuento = 0, 1, 0) FROM res.Reserva WHERE IdReserva = @R2);
EXEC #Verifica 'Aprobaciones: el descuento del 20 % no se aplica mientras esté pendiente', @ok;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''Cliente estratégico'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: el Jefe General aprueba el descuento', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(r.MontoDescuento = ROUND(r.Subtotal * 0.20, 2), 1, 0) FROM res.Reserva r WHERE r.IdReserva = @R2);
EXEC #Verifica 'Aprobaciones: el descuento quedó aplicado y recalculado', @ok;
-- Cancelación excepcional y devolución
EXEC res.sp_SolicitarCancelacionExcepcional @R3, 10, 'Emergencia médica', @Rec, @Sol OUTPUT;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''Se acepta la constancia'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: cancelación excepcional aprobada', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(r.Estado = 'CANCELADA' AND c.PorcentajeAplicado = 10, 1, 0)
           FROM res.Reserva r JOIN res.Cancelacion c ON c.IdReserva = r.IdReserva WHERE r.IdReserva = @R3);
EXEC #Verifica 'Aprobaciones: la reservación se canceló con la penalización autorizada (10 %)', @ok;
SET @s = CONCAT(N'EXEC res.sp_CancelarReserva @IdReserva = ', @R2, ', @Motivo = ''x'', @IdUsuario = ', @Rec, ', @IdSolicitudAprobacion = ', @Sol, ';');
EXEC #Espera 'Aprobaciones: una aprobación de cancelación no se reutiliza', @Rec, 50278, @s;
SET @s = CONCAT(N'EXEC res.sp_RegistrarPago ', @R3, ', ''REEMBOLSO'', ''SINPE'', 1000, NULL, ', @Adm, ';');
EXEC #Espera 'Aprobaciones: una devolución fuera de política se rechaza sin aprobación', @Adm, 50277, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC res.sp_SolicitarDevolucionExcepcional ', @R3, ', 1000, ''SINPE'', ''Compensación'', ', @Adm, ', @x OUTPUT;
                  EXEC adm.sp_ResolverSolicitud @x, 1, ''Autorizada'', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: devolución excepcional solicitada y aprobada', @Adm, NULL, @s;
SET @ok = (SELECT IIF(COUNT(*) = 1, 1, 0) FROM res.Pago WHERE IdReserva = @R3 AND TipoMovimiento = 'REEMBOLSO' AND Referencia LIKE 'APR-%');
EXEC #Verifica 'Aprobaciones: el reembolso quedó registrado con la referencia de la solicitud', @ok;
-- Parámetros
SET @s = CONCAT(N'DECLARE @x INT; EXEC adm.sp_ActualizarParametro ''MIN_EMPAQUE'', 6, NULL, ', @Adm, ', @x OUTPUT;');
EXEC #Espera 'Configuración: un parámetro operativo se guarda directo', @Adm, NULL, @s;
SET @ok = (SELECT IIF(Valor = 6, 1, 0) FROM dbo.Parametro WHERE Clave = 'MIN_EMPAQUE');
EXEC #Verifica 'Configuración: MIN_EMPAQUE = 6', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC adm.sp_ActualizarParametro ''PCT_ANTICIPO'', 150, NULL, ', @Adm, ', @x OUTPUT;');
EXEC #Espera 'Configuración: valida el rango permitido', @Adm, 50284, @s;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Adm;
EXEC adm.sp_ActualizarParametro 'PCT_ANTICIPO', 40, 'Más garantía en temporada', @Adm, @Sol OUTPUT;
SET @ok = (SELECT IIF(Valor = 30 AND @Sol IS NOT NULL, 1, 0) FROM dbo.Parametro WHERE Clave = 'PCT_ANTICIPO');
EXEC #Verifica 'Configuración: el anticipo (sensible) queda pendiente del Jefe General', @ok;
SET @s = CONCAT(N'EXEC adm.sp_ResolverSolicitud ', @Sol, ', 1, ''De acuerdo'', ', @Jefe, ';');
EXEC #Espera 'Configuración: el Jefe General aprueba el anticipo', @Jefe, NULL, @s;
SET @ok = (SELECT IIF(Valor = 40, 1, 0) FROM dbo.Parametro WHERE Clave = 'PCT_ANTICIPO');
EXEC #Verifica 'Configuración: PCT_ANTICIPO = 40', @ok;
-- Consultas
SET @s = CONCAT(N'EXEC adm.sp_PanelAprobaciones ', @Jefe, '; EXEC adm.sp_ListarSolicitudes @IdUsuario = ', @Jefe, '; EXEC adm.sp_ObtenerSolicitud ', @Sol, ', ', @Jefe, ';');
EXEC #Espera 'Aprobaciones: consultas del Jefe General', @Jefe, NULL, @s;
SET @s = CONCAT(N'EXEC adm.sp_PanelAprobaciones ', @Rec, ';');
EXEC #Espera 'Aprobaciones: la recepcionista no ve el módulo', @Rec, 50100, @s;
IF OBJECT_ID('tempdb..#Mias') IS NOT NULL DROP TABLE #Mias;
CREATE TABLE #Mias (TotalFilas INT, IdSolicitud INT, CodigoSolicitud VARCHAR(10), Tipo VARCHAR(30), Entidad VARCHAR(20), IdEntidad INT,
                    Referencia VARCHAR(50), Resumen VARCHAR(300), Motivo VARCHAR(500), Estado VARCHAR(10), SolicitadoPor INT,
                    Solicitante VARCHAR(170), FechaSolicitud DATETIME2(0), ResueltoPor INT, Resolutor VARCHAR(170), FechaResolucion DATETIME2(0),
                    MotivoResolucion VARCHAR(500), FechaEjecucion DATETIME2(0), ResultadoEjecucion VARCHAR(300));
INSERT #Mias EXEC adm.sp_ListarSolicitudes @IdUsuario = @Rec;
SET @ok = (SELECT IIF(COUNT(*) > 0 AND MIN(SolicitadoPor) = @Rec AND MAX(SolicitadoPor) = @Rec, 1, 0) FROM #Mias);
EXEC #Verifica 'Aprobaciones: sin el módulo, cada quien ve solo sus solicitudes', @ok;
GO
/* ---------- 5. CONFIGURACIÓN: información, horarios y notificaciones ---------- */
DECLARE @Adm INT = (SELECT Valor FROM #V WHERE Clave = 'ADMIN'), @Mes INT = (SELECT Valor FROM #V WHERE Clave = 'MESERO'),
        @Lin INT = (SELECT Valor FROM #V WHERE Clave = 'LINEA_R1'), @s NVARCHAR(MAX), @ok BIT,
        @Jugo INT = (SELECT TOP 1 p.IdProducto FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area = 'BAR'),
        @Ahora TIME(0) = CAST(dbo.fn_AhoraCostaRica() AS TIME(0));
SET @s = CONCAT(N'EXEC adm.sp_GuardarInformacionHotel ''Hotel de Prueba'', ''2222-2222'', ''info@hotel.test'', ''San José'', ', @Adm, ';
                  EXEC adm.sp_GuardarLogoHotel ''logo.png'', ', @Adm, '; EXEC adm.sp_ObtenerInformacionHotel;');
EXEC #Espera 'Configuración: guarda la información del hotel y el logotipo', @Adm, NULL, @s;
DECLARE @Abre TIME(0) = DATEADD(HOUR, 2, @Ahora), @Cierra TIME(0) = DATEADD(HOUR, 3, @Ahora);
SET @s = CONCAT(N'EXEC adm.sp_GuardarHorario ''COCTELERIA'', ''', CONVERT(VARCHAR(8), @Abre, 108), ''', ''', CONVERT(VARCHAR(8), @Cierra, 108), ''', 1, ', @Adm, ';');
EXEC #Espera 'Configuración: guarda el horario de coctelería', @Adm, NULL, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC coc.sp_CrearPedido @IdReservaHabitacion = ', @Lin, ', @Items = ''[{"IdProducto":', @Jugo,
                ',"Cantidad":1}]'', @IdPedido = @x OUTPUT, @Destino = ''RESTAURANTE'', @Ubicacion = ''Mesa 1'', @SoloBar = 1;');
EXEC #Espera 'Configuración: fuera de horario coctelería no recibe pedidos', @Mes, 50251, @s;
SET @s = CONCAT(N'EXEC adm.sp_GuardarHorario ''COCTELERIA'', ''', CONVERT(VARCHAR(8), @Abre, 108), ''', ''', CONVERT(VARCHAR(8), @Cierra, 108), ''', 0, ', @Adm, ';
                  EXEC adm.sp_ListarHorarios ', @Adm, ';');
EXEC #Espera 'Configuración: desactivar el horario quita la restricción', @Adm, NULL, @s;
SET @s = CONCAT(N'EXEC adm.sp_GuardarPreferenciaNotificacion ''RECUPERAR_PASSWORD'', 0, ', @Adm, ';');
EXEC #Espera 'Configuración: los correos de seguridad no se pueden apagar', @Adm, 50286, @s;
SET @s = CONCAT(N'EXEC adm.sp_GuardarPreferenciaNotificacion ''RESERVA_CREADA'', 0, ', @Adm, ';
                  INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo) VALUES (''x@hotel.test'', N''Prueba'', N''Prueba'', ''RESERVA_CREADA'');');
EXEC #Espera 'Configuración: desactiva los correos de reservación creada', @Adm, NULL, @s;
SET @ok = (SELECT TOP 1 IIF(Estado = 'OMITIDO', 1, 0) FROM dbo.ColaCorreo WHERE Destinatario = 'x@hotel.test' ORDER BY IdCorreo DESC);
EXEC #Verifica 'Configuración: el correo desactivado queda OMITIDO (no se envía)', @ok;
SET @s = CONCAT(N'EXEC adm.sp_ListarParametros ', @Adm, '; EXEC adm.sp_ListarPreferenciasNotificacion ', @Adm, ';');
EXEC #Espera 'Configuración: consultas', @Adm, NULL, @s;
GO
/* ---------- 6. COTIZACIONES ---------- */
DECLARE @Rec INT = (SELECT Valor FROM #V WHERE Clave = 'RECEPCIONISTA'), @Cli INT = (SELECT Valor FROM #V WHERE Clave = 'CLIENTE'),
        @Hoy DATE = CAST(SYSDATETIME() AS DATE), @s NVARCHAR(MAX), @ok BIT, @C1 INT, @C2 INT, @Reservas INT, @Bloqueos INT,
        @Jugo INT = (SELECT TOP 1 p.IdProducto FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area = 'BAR');
DECLARE @Ent DATE = DATEADD(DAY, 40, @Hoy), @Sal DATE = DATEADD(DAY, 43, @Hoy);
SET @s = CONCAT(N'EXEC res.sp_GuardarCotizacion @NombreCliente = ''Ana Prueba'', @Correo = ''ana@hotel.test'', @FechaEntrada = ''', @Ent,
                ''', @FechaSalida = ''', @Sal, ''', @Habitaciones = ''[{"IdTipoHabitacion":2,"Cantidad":2,"Adultos":2,"Ninos":1}]'',
                  @Servicios = ''[{"IdProducto":', @Jugo, ',"Cantidad":4}]'', @SoloCalcular = 1, @IdUsuario = ', @Rec, ';');
EXEC #Espera 'Cotizaciones: calcula sin guardar', @Rec, NULL, @s;
SELECT @Reservas = COUNT(*) FROM res.Reserva;
EXEC sys.sp_set_session_context @key = N'IdUsuario', @value = @Rec;
EXEC res.sp_GuardarCotizacion @NombreCliente = 'Ana Prueba', @Correo = 'ana@hotel.test', @FechaEntrada = @Ent, @FechaSalida = @Sal,
     @Habitaciones = '[{"IdTipoHabitacion":2,"Cantidad":2,"Adultos":2,"Ninos":1}]', @IdUsuario = @Rec, @IdCotizacionGuardada = @C1 OUTPUT;
SET @ok = (SELECT IIF(c.Subtotal = 2 * hab.fn_CotizarHospedaje(2, @Ent, @Sal, 3) AND c.Total > c.Subtotal
                      AND c.Anticipo = ROUND((c.Subtotal - c.MontoDescuento + ROUND((c.Subtotal - c.MontoDescuento) * dbo.fn_Param('PCT_IVA') / 100, 2)) * c.PorcentajeAnticipo / 100, 2)
                      AND (SELECT COUNT(*) FROM res.Reserva) = @Reservas, 1, 0)
           FROM res.Cotizacion c WHERE c.IdCotizacion = @C1);
EXEC #Verifica 'Cotizaciones: guarda el cálculo y NO crea reservaciones', @ok;
SET @s = CONCAT(N'DECLARE @x INT; EXEC res.sp_ConvertirCotizacion @IdCotizacion = ', @C1, ', @IdUsuario = ', @Rec, ', @IdReserva = @x OUTPUT;');
EXEC #Espera 'Cotizaciones: sin cliente registrado no se convierte', @Rec, 50299, @s;
SET @s = CONCAT(N'DECLARE @x INT; EXEC res.sp_ConvertirCotizacion @IdCotizacion = ', @C1, ', @IdCliente = ', @Cli, ', @IdUsuario = ', @Rec, ', @IdReserva = @x OUTPUT;');
EXEC #Espera 'Cotizaciones: convierte en reservación por el proceso normal', @Rec, NULL, @s;
SET @ok = (SELECT IIF(c.Estado = 'ACEPTADA' AND r.Estado = 'PENDIENTE' AND r.FechaExpiracion IS NOT NULL AND r.AnticipoRequerido > 0, 1, 0)
           FROM res.Cotizacion c JOIN res.Reserva r ON r.IdReserva = c.IdReserva WHERE c.IdCotizacion = @C1);
EXEC #Verifica 'Cotizaciones: la reservación queda PENDIENTE con bloqueo temporal y anticipo', @ok;
EXEC #Espera 'Cotizaciones: no se convierte dos veces', @Rec, 50294, @s;
EXEC res.sp_GuardarCotizacion @IdCliente = @Cli, @FechaEntrada = @Ent, @FechaSalida = @Sal,
     @Habitaciones = '[{"IdTipoHabitacion":4,"Cantidad":1,"Adultos":2,"Ninos":0}]', @IdUsuario = @Rec, @IdCotizacionGuardada = @C2 OUTPUT;
SET @s = CONCAT(N'DECLARE @x INT; EXEC res.sp_GuardarCotizacion @IdCotizacion = ', @C2, ', @IdCliente = ', @Cli, ', @FechaEntrada = ''', @Ent,
                ''', @FechaSalida = ''', @Sal, ''', @Habitaciones = ''[{"IdTipoHabitacion":3,"Cantidad":1,"Adultos":4,"Ninos":0}]'', @IdUsuario = ', @Rec,
                ', @IdCotizacionGuardada = @x OUTPUT; EXEC res.sp_RechazarCotizacion ', @C2, ', ''El cliente eligió otro hotel'', ', @Rec, ';');
EXEC #Espera 'Cotizaciones: edita y rechaza', @Rec, NULL, @s;
SET @s = CONCAT(N'EXEC res.sp_PanelCotizaciones ', @Rec, '; EXEC res.sp_ListarCotizaciones @IdUsuario = ', @Rec, '; EXEC res.sp_ObtenerCotizacion ', @C1, ', ', @Rec, ';');
EXEC #Espera 'Cotizaciones: consultas', @Rec, NULL, @s;
GO
/* ---------- 7. PERMISOS DE LA CUENTA DE LA API (rol_api) ---------- */
DECLARE @Jefe INT = (SELECT Valor FROM #V WHERE Clave = 'JEFE'), @s NVARCHAR(MAX);
IF DATABASE_PRINCIPAL_ID('hotel_api') IS NOT NULL
BEGIN
    SET @s = CONCAT(N'EXECUTE AS USER = ''hotel_api''; EXEC adm.sp_PanelAprobaciones ', @Jefe, '; EXEC hab.sp_PanelParqueo ', @Jefe,
                    '; EXEC coc.sp_PanelBar ', @Jefe, '; EXEC res.sp_PanelCotizaciones ', @Jefe, '; REVERT;');
    EXEC #Espera 'rol_api: ejecuta los procedimientos nuevos', @Jefe, NULL, @s;
    EXEC #Espera 'rol_api: no lee tablas de adm directamente', @Jefe, 229,
         N'EXECUTE AS USER = ''hotel_api''; SELECT COUNT(*) FROM adm.SolicitudAprobacion; REVERT;';
    EXEC #Espera 'rol_api: no ejecuta los procedimientos internos de aprobación', @Jefe, 229,
         N'EXECUTE AS USER = ''hotel_api''; DECLARE @x INT; EXEC adm.sp_CrearSolicitud ''OTRA'', ''GENERAL'', NULL, NULL, ''x'', ''{}'', ''x'', 1, 1, @x OUTPUT; REVERT;';
    EXEC #Espera 'rol_api: no escribe tablas nuevas directamente', @Jefe, 229,
         N'EXECUTE AS USER = ''hotel_api''; INSERT hab.EspacioParqueo(Codigo) VALUES (''Z-1''); REVERT;';
    EXEC #Espera 'rol_api: no borra registros de parqueo', @Jefe, 229,
         N'EXECUTE AS USER = ''hotel_api''; DELETE hab.EstanciaParqueo WHERE 1 = 0; REVERT;';
END
GO
SELECT COUNT(*) AS Pruebas, SUM(IIF(Resultado = 'OK', 1, 0)) AS Correctas, SUM(IIF(Resultado = 'FALLO', 1, 0)) AS Fallidas FROM #R;
SELECT N, Resultado, Prueba, Detalle FROM #R ORDER BY N;
