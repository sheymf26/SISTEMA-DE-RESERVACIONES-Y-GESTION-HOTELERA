/* 010 — Backend completo: Fase 5 (recepción, facturación, pagos, recuperación de contraseña) para bases que ya existían,
   corrección de permisos de rh.sp_RegistrarEmpleado, apoyo a planilla (Fase 7) y reportes (Fase 8).
   Es idempotente: se puede volver a ejecutar sin efectos. Requiere 008 y 009 y el esquema con dbo.Persona.
   Orden de una instalación nueva: HotelDB_Proyecto.sql, 001, 008, 009, 010. */
USE HotelDB;
GO
SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 9)
    THROW 50903, N'Aplique primero la actualización 009.', 1;
IF OBJECT_ID('dbo.Persona', 'U') IS NULL
    THROW 50904, N'Esta actualización requiere el esquema con dbo.Persona (HotelDB_Proyecto.sql).', 1;
GO

/* ---------- Fase 5: tablas, columnas y datos (ya vienen en HotelDB_Proyecto.sql; aquí solo si faltan) ---------- */
IF OBJECT_ID('seg.RecuperacionPassword', 'U') IS NULL
BEGIN
    CREATE TABLE seg.RecuperacionPassword(
        IdRecuperacion  BIGINT IDENTITY(1,1) CONSTRAINT PK_RecuperacionPassword PRIMARY KEY,
        IdUsuario       INT NOT NULL CONSTRAINT FK_Recuperacion_Usuario REFERENCES seg.Usuario(IdUsuario),
        TokenHash       BINARY(32) NOT NULL CONSTRAINT UQ_Recuperacion_Hash UNIQUE,
        IpOrigen        VARCHAR(45) NULL,
        FechaCreacion   DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
        FechaExpiracion DATETIME2(0) NOT NULL,
        FechaUso        DATETIME2(0) NULL,
        CONSTRAINT CK_Recuperacion_Exp CHECK (FechaExpiracion > FechaCreacion));
    CREATE INDEX IX_Recuperacion_Usuario ON seg.RecuperacionPassword(IdUsuario, FechaCreacion);
END
IF COL_LENGTH('res.Pago', 'MotivoAnulacion') IS NULL
BEGIN
    ALTER TABLE res.Pago ADD MotivoAnulacion VARCHAR(200) NULL, FechaAnulacion DATETIME2(0) NULL,
        AnuladoPor INT NULL CONSTRAINT FK_Pago_Anulador REFERENCES seg.Usuario(IdUsuario);
END
GO
IF OBJECT_ID('res.CK_Pago_Anulacion', 'C') IS NULL
    ALTER TABLE res.Pago ADD CONSTRAINT CK_Pago_Anulacion CHECK ((Anulado = 0 AND MotivoAnulacion IS NULL AND FechaAnulacion IS NULL)
                                                              OR (Anulado = 1 AND MotivoAnulacion IS NOT NULL AND FechaAnulacion IS NOT NULL));
IF OBJECT_ID('dbo.CK_ColaCorreo_Tipo', 'C') IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_ColaCorreo_Tipo' AND definition LIKE '%RECUPERAR_PASSWORD%')
BEGIN
    ALTER TABLE dbo.ColaCorreo DROP CONSTRAINT CK_ColaCorreo_Tipo;
    ALTER TABLE dbo.ColaCorreo ADD CONSTRAINT CK_ColaCorreo_Tipo CHECK (Tipo IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA',
        'RESERVA_EXPIRADA','CAMBIO_RESERVA','FACTURA_EMITIDA','FACTURA_ANULADA','ABONO_VENCIDO','RECUPERAR_PASSWORD'));
END
INSERT dbo.Parametro(Clave, Valor, Descripcion)
SELECT v.Clave, v.Valor, v.Descripcion
FROM (VALUES ('MIN_VIGENCIA_RECUPERACION', 30, 'Minutos de vigencia del enlace de "olvidé mi contraseña"'),
             ('MAX_RECUPERACIONES_HORA',    3, 'Enlaces de recuperación que un usuario puede pedir por hora'),
             ('MAX_INTENTOS_CORREO',        5, 'Intentos de envío de un correo antes de marcarlo con ERROR')) v(Clave, Valor, Descripcion)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Parametro p WHERE p.Clave = v.Clave);
INSERT dbo.TransicionEstado(Entidad, EstadoOrigen, EstadoDestino)
SELECT 'RESERVA', 'CONFIRMADA', 'PENDIENTE'
WHERE NOT EXISTS (SELECT 1 FROM dbo.TransicionEstado WHERE Entidad = 'RESERVA' AND EstadoOrigen = 'CONFIRMADA' AND EstadoDestino = 'PENDIENTE');
GO

/* ---------- Fase 5: procedimientos (mismo código que la sección 18b de HotelDB_Proyecto.sql) ---------- */
CREATE OR ALTER PROCEDURE res.sp_AnularPago @IdPago INT, @Motivo VARCHAR(200), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    DECLARE @IdReserva INT, @Anulado BIT, @Estado VARCHAR(12);
    IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50097, N'Indique el motivo de la anulación del pago.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdReserva = IdReserva, @Anulado = Anulado FROM res.Pago WITH (UPDLOCK) WHERE IdPago = @IdPago;
        IF @IdReserva IS NULL THROW 50094, N'El pago no existe.', 1;
        IF @Anulado = 1 THROW 50095, N'El pago ya está anulado.', 1;
        SELECT @Estado = Estado FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IN ('CANCELADA','EXPIRADA','NO_SHOW')
            THROW 50096, N'La reservación está cerrada (cancelada, expirada o no presentada): sus pagos ya no se anulan.', 1;
        IF EXISTS (SELECT 1 FROM fac.Factura WHERE IdReserva = @IdReserva AND Estado <> 'ANULADA' AND TipoDocumento <> 'NC')
            THROW 50098, N'La reservación tiene un comprobante vigente: anúlelo con nota de crédito antes de anular el pago.', 1;
        UPDATE res.Pago SET Anulado = 1, MotivoAnulacion = LTRIM(RTRIM(@Motivo)), FechaAnulacion = SYSDATETIME(), AnuladoPor = @IdUsuario
        WHERE IdPago = @IdPago;
        UPDATE res.Reserva
        SET Estado = 'PENDIENTE', FechaModificacion = SYSDATETIME(),
            FechaExpiracion = DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME())
        WHERE IdReserva = @IdReserva AND Estado = 'CONFIRMADA' AND MontoPagado < AnticipoRequerido;
        IF @@ROWCOUNT > 0 EXEC res.sp_GenerarPlanAbonos @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
CREATE OR ALTER PROCEDURE seg.sp_SolicitarRecuperacion @Login VARCHAR(150), @TokenHash BINARY(32), @Enlace VARCHAR(400), @Ip VARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdUsuario INT, @Correo VARCHAR(150), @Nombre VARCHAR(60),
            @Min INT = CAST(dbo.fn_Param('MIN_VIGENCIA_RECUPERACION') AS INT),
            @Max INT = CAST(dbo.fn_Param('MAX_RECUPERACIONES_HORA') AS INT);
    SELECT @IdUsuario = u.IdUsuario, @Correo = p.Correo, @Nombre = p.Nombre
    FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    WHERE (u.NombreUsuario = @Login OR p.Correo = @Login) AND u.Activo = 1;
    IF @IdUsuario IS NULL RETURN;
    IF (SELECT COUNT(*) FROM seg.RecuperacionPassword
        WHERE IdUsuario = @IdUsuario AND FechaCreacion > DATEADD(HOUR, -1, SYSDATETIME())) >= @Max RETURN;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE seg.RecuperacionPassword SET FechaUso = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaUso IS NULL;
        INSERT seg.RecuperacionPassword(IdUsuario, TokenHash, IpOrigen, FechaExpiracion)
        VALUES (@IdUsuario, @TokenHash, @Ip, DATEADD(MINUTE, @Min, SYSDATETIME()));
        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        VALUES (@Correo, N'Recuperación de contraseña',
                CONCAT(N'Hola ', @Nombre, N'. Para crear una contraseña nueva abra este enlace (vence en ', @Min, N' minutos): ',
                       @Enlace, N' . Si usted no lo pidió, ignore este correo: su contraseña actual sigue funcionando.'),
                'RECUPERAR_PASSWORD', @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
CREATE OR ALTER PROCEDURE seg.sp_RestablecerPassword @TokenHash BINARY(32), @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdUsuario INT;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdUsuario = r.IdUsuario
        FROM seg.RecuperacionPassword r WITH (UPDLOCK)
        JOIN seg.Usuario u ON u.IdUsuario = r.IdUsuario
        WHERE r.TokenHash = @TokenHash AND r.FechaUso IS NULL AND r.FechaExpiracion > SYSDATETIME() AND u.Activo = 1;
        IF @IdUsuario IS NULL THROW 50114, N'El enlace de recuperación no es válido o ya venció. Solicite uno nuevo.', 1;
        UPDATE seg.RecuperacionPassword SET FechaUso = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaUso IS NULL;
        UPDATE seg.Usuario SET PasswordHash = @PasswordHash, DebeCambiarPassword = 0, IntentosFallidos = 0, BloqueadoHasta = NULL
        WHERE IdUsuario = @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO

/* ---------- Seguridad: arranque con el Jefe General ---------- */
-- Antes: si no había un ADMIN activo, solo dejaba crear un ADMIN (50104). Con el Jefe General de 008 nunca hay ADMIN
-- y por eso no se podía crear ningún usuario del personal. El primer usuario lo crea seg.sp_AprovisionarJefe;
-- desde ahí, un rol del sistema siempre exige SEGURIDAD:C. Los roles de la app (CLIENTE) siguen igual
CREATE OR ALTER PROCEDURE seg.sp_CrearUsuario
    @IdPersona INT, @NombreUsuario VARCHAR(50), @PasswordHash VARCHAR(255), @CodigoRol VARCHAR(30),
    @IdUsuarioAdmin INT = NULL, @IdUsuario INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ambito VARCHAR(7) = (SELECT Ambito FROM seg.Rol WHERE Codigo = @CodigoRol AND Activo = 1);
    IF @Ambito IS NULL THROW 50105, N'El rol indicado no existe o está inactivo.', 1;
    IF @Ambito = 'SISTEMA' EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'C';
    IF EXISTS (SELECT 1 FROM seg.Usuario WHERE IdUsuario = @IdPersona)
        THROW 50108, N'La persona ya tiene un usuario: asígnele el rol en lugar de crear otro usuario.', 1;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRAN;
        INSERT seg.Usuario(IdUsuario, NombreUsuario, PasswordHash) VALUES (@IdPersona, @NombreUsuario, @PasswordHash);
        SET @IdUsuario = @IdPersona;
        INSERT seg.UsuarioRol(IdUsuario, IdRol) SELECT @IdUsuario, IdRol FROM seg.Rol WHERE Codigo = @CodigoRol;
        IF @tc = 0 COMMIT;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

/* ---------- Fase 7: empleados y planilla ---------- */
-- Antes solo exigía permiso si existía un ADMIN activo; con el Jefe General (008) ya no hay ADMIN y cualquiera podía registrar.
-- El primer empleado ahora lo crea seg.sp_AprovisionarJefe, así que el permiso se exige siempre
CREATE OR ALTER PROCEDURE rh.sp_RegistrarEmpleado
    @TipoIdentificacion VARCHAR(15), @Identificacion VARCHAR(30), @Nombre VARCHAR(60), @Apellidos VARCHAR(100),
    @Correo VARCHAR(150), @Telefono VARCHAR(20) = NULL, @IdPuesto INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2),
    @CuentaIBAN VARCHAR(22) = NULL, @FechaIngreso DATE, @IdUsuarioAdmin INT = NULL, @IdEmpleado INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'PLANILLA', 'C';
    IF NOT EXISTS (SELECT 1 FROM rh.Puesto WHERE IdPuesto = @IdPuesto AND Activo = 1)
        THROW 50132, N'El puesto no existe o está inactivo.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.sp_ObtenerOCrearPersona @TipoIdentificacion, @Identificacion, @Nombre, @Apellidos, @Correo, @Telefono,
             @IdPersona = @IdEmpleado OUTPUT;
        IF EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdEmpleado)
            THROW 50182, N'La persona ya está registrada como empleado.', 1;
        INSERT rh.Empleado(IdEmpleado, IdPuesto, TipoSalario, MontoSalario, CuentaIBAN, FechaIngreso)
        VALUES (@IdEmpleado, @IdPuesto, @TipoSalario, @MontoSalario, @CuentaIBAN, @FechaIngreso);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
-- Planilla generada con errores (horas que faltaban, periodo equivocado): se anula y se genera otra. Una pagada no se anula
CREATE OR ALTER PROCEDURE rh.sp_AnularPlanilla @IdPlanilla INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'A';
    UPDATE rh.Planilla SET Estado = 'ANULADA' WHERE IdPlanilla = @IdPlanilla AND Estado IN ('BORRADOR','APROBADA');
    IF @@ROWCOUNT = 0 THROW 50130, N'La planilla no existe, ya está anulada o ya se pagó.', 1;
END
GO
-- Las horas de un periodo ya aprobado o pagado no cambian: cambiarlas descuadraría lo que se pagó
CREATE OR ALTER TRIGGER rh.trg_RegistroHoras_Control ON rh.RegistroHoras AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50133, N'Un registro de horas no cambia de empleado: regístrelo de nuevo.', 1;
    IF EXISTS (SELECT 1 FROM (SELECT Fecha FROM inserted UNION SELECT Fecha FROM deleted) x
               JOIN rh.Planilla p ON x.Fecha BETWEEN p.FechaInicio AND p.FechaFin
               WHERE p.Estado IN ('APROBADA','PAGADA'))
        THROW 50131, N'Ese día ya pertenece a una planilla aprobada o pagada: sus horas no se modifican.', 1;
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'rh.RegistroHoras', IIF(d.IdRegistro IS NULL, 'INSERT', 'UPDATE'), i.IdRegistro,
           CASE WHEN d.IdRegistro IS NOT NULL THEN (SELECT d.Fecha, d.HorasOrdinarias, d.HorasExtra, d.Aprobado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.IdEmpleado, i.Fecha, i.HorasOrdinarias, i.HorasExtra, i.Aprobado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdRegistro = i.IdRegistro;
END
GO

/* ---------- Fase 8: reportes (módulo REPORTES) ---------- */
IF SCHEMA_ID('rep') IS NULL EXEC (N'CREATE SCHEMA rep');
GO
-- Validación común de los reportes: permiso REPORTES:V y rango de máximo un año
CREATE OR ALTER PROCEDURE rep.sp_ValidarRango @IdUsuario INT, @Desde DATE, @Hasta DATE
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'REPORTES', 'V';
    IF @Desde IS NULL OR @Hasta IS NULL OR @Hasta < @Desde THROW 50190, N'El rango de fechas no es válido.', 1;
    IF DATEDIFF(DAY, @Desde, @Hasta) > 366 THROW 50191, N'El rango máximo de un reporte es de un año.', 1;
END
GO
/* Ingresos facturados por día o por mes. Las notas de crédito restan en la fecha en que se emiten.
   Los montos por concepto van sin IVA y ya con el descuento aplicado */
CREATE OR ALTER PROCEDURE rep.sp_Ingresos @IdUsuario INT, @Desde DATE, @Hasta DATE, @Agrupacion VARCHAR(3) = 'DIA'
AS
BEGIN
    SET NOCOUNT ON;
    EXEC rep.sp_ValidarRango @IdUsuario, @Desde, @Hasta;
    IF @Agrupacion NOT IN ('DIA','MES') THROW 50192, N'La agrupación debe ser DIA o MES.', 1;
    SELECT CASE @Agrupacion WHEN 'MES' THEN DATEFROMPARTS(YEAR(f.FechaEmision), MONTH(f.FechaEmision), 1)
                            ELSE CAST(f.FechaEmision AS DATE) END AS Periodo,
           SUM(IIF(f.TipoDocumento <> 'NC', 1, 0)) AS Comprobantes,
           SUM(IIF(f.TipoDocumento = 'NC', 1, 0)) AS NotasCredito,
           SUM(s.Signo * l.Hospedaje) AS Hospedaje,
           SUM(s.Signo * l.Servicio) AS ServicioHabitacion,
           SUM(s.Signo * l.Penalizacion) AS Penalizaciones,
           SUM(s.Signo * f.Descuento) AS Descuentos,
           SUM(s.Signo * f.Impuesto) AS Impuestos,
           SUM(s.Signo * f.Total) AS Total
    FROM fac.Factura f
    CROSS APPLY (SELECT IIF(f.TipoDocumento = 'NC', -1, 1) AS Signo) s
    CROSS APPLY (SELECT ISNULL(SUM(IIF(d.TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA'), d.SubTotal, 0)), 0) AS Hospedaje,
                        ISNULL(SUM(IIF(d.TipoLinea IN ('SERVICIO_HABITACION','CARGO_SERVICIO'), d.SubTotal, 0)), 0) AS Servicio,
                        ISNULL(SUM(IIF(d.TipoLinea = 'PENALIZACION', d.SubTotal, 0)), 0) AS Penalizacion
                 FROM fac.FacturaDetalle d WHERE d.IdFactura = f.IdFactura) l
    WHERE f.FechaEmision >= @Desde AND f.FechaEmision < DATEADD(DAY, 1, @Hasta)
    GROUP BY CASE @Agrupacion WHEN 'MES' THEN DATEFROMPARTS(YEAR(f.FechaEmision), MONTH(f.FechaEmision), 1)
                              ELSE CAST(f.FechaEmision AS DATE) END
    ORDER BY Periodo;
END
GO
/* Ocupación por noche: habitaciones con huésped confirmado, en casa o que ya salió (las pendientes no cuentan).
   TarifaPromedio (ADR) = hospedaje / ocupadas; IngresoPorHabitacion (RevPAR) = hospedaje / habitaciones activas.
   Las habitaciones activas son las de hoy: si se desactivó alguna en el periodo, el porcentaje histórico es aproximado */
CREATE OR ALTER PROCEDURE rep.sp_Ocupacion @IdUsuario INT, @Desde DATE, @Hasta DATE
AS
BEGIN
    SET NOCOUNT ON;
    EXEC rep.sp_ValidarRango @IdUsuario, @Desde, @Hasta;
    DECLARE @Total INT = (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1);
    WITH dias AS (
        SELECT TOP (DATEDIFF(DAY, @Desde, @Hasta) + 1) DATEADD(DAY, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1, @Desde) AS Fecha
        FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) a(n)
        CROSS JOIN (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) b(n)
        CROSS JOIN (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) c(n)
    ), noches AS (
        SELECT n.Fecha, lin.IdHabitacion, n.PrecioNoche + n.PrecioPersonaExtra * lin.PersonasExtra AS Monto
        FROM res.ReservaHabitacion lin
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        JOIN res.ReservaHabitacionNoche n ON n.IdReservaHabitacion = lin.IdReservaHabitacion
                                         AND n.Fecha >= lin.FechaDesde AND n.Fecha < lin.FechaHasta
        WHERE lin.Estado IN ('ACTIVA','FINALIZADA') AND r.Estado IN ('CONFIRMADA','CHECKIN','CHECKOUT')
          AND n.Fecha BETWEEN @Desde AND @Hasta
    )
    SELECT d.Fecha, @Total AS Habitaciones, COUNT(DISTINCT x.IdHabitacion) AS Ocupadas,
           CAST(IIF(@Total = 0, 0, COUNT(DISTINCT x.IdHabitacion) * 100.0 / @Total) AS DECIMAL(5,2)) AS PorcentajeOcupacion,
           CAST(ISNULL(SUM(x.Monto), 0) AS DECIMAL(12,2)) AS IngresoHospedaje,
           CAST(ISNULL(SUM(x.Monto) / NULLIF(COUNT(DISTINCT x.IdHabitacion), 0), 0) AS DECIMAL(12,2)) AS TarifaPromedio,
           CAST(IIF(@Total = 0, 0, ISNULL(SUM(x.Monto), 0) / @Total) AS DECIMAL(12,2)) AS IngresoPorHabitacion
    FROM dias d LEFT JOIN noches x ON x.Fecha = d.Fecha
    GROUP BY d.Fecha
    ORDER BY d.Fecha;
END
GO
-- Clientes con más estadías (check-in o check-out) que entraron en el periodo
CREATE OR ALTER PROCEDURE rep.sp_ClientesFrecuentes @IdUsuario INT, @Desde DATE, @Hasta DATE, @Top INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    EXEC rep.sp_ValidarRango @IdUsuario, @Desde, @Hasta;
    SELECT TOP (IIF(@Top BETWEEN 1 AND 100, @Top, 20))
           c.IdCliente, CONCAT(p.Nombre, ' ', p.Apellidos) AS Cliente, p.Correo, c.EsFrecuente, c.EstadiasCompletadas,
           COUNT(*) AS Estadias, SUM(DATEDIFF(DAY, r.FechaEntrada, r.FechaSalida)) AS Noches,
           SUM(r.Total) AS TotalReservado, MAX(r.FechaSalida) AS UltimaSalida
    FROM res.Reserva r
    JOIN res.Cliente c   ON c.IdCliente = r.IdCliente
    JOIN dbo.Persona p   ON p.IdPersona = c.IdCliente
    WHERE r.Estado IN ('CHECKIN','CHECKOUT') AND r.FechaEntrada BETWEEN @Desde AND @Hasta
    GROUP BY c.IdCliente, p.Nombre, p.Apellidos, p.Correo, c.EsFrecuente, c.EstadiasCompletadas
    ORDER BY Estadias DESC, TotalReservado DESC, c.IdCliente;
END
GO
-- Productos del menú más vendidos (pedidos entregados en el periodo)
CREATE OR ALTER PROCEDURE rep.sp_ProductosMasVendidos @IdUsuario INT, @Desde DATE, @Hasta DATE, @Top INT = 20
AS
BEGIN
    SET NOCOUNT ON;
    EXEC rep.sp_ValidarRango @IdUsuario, @Desde, @Hasta;
    SELECT TOP (IIF(@Top BETWEEN 1 AND 100, @Top, 20))
           pm.IdProducto, CAST(pm.Nombre AS VARCHAR(80)) AS Producto, CAST(cm.Nombre AS VARCHAR(50)) AS Categoria,
           SUM(pd.Cantidad) AS Cantidad, SUM(pd.Subtotal) AS Ingreso, COUNT(DISTINCT p.IdPedido) AS Pedidos
    FROM coc.PedidoDetalle pd
    JOIN coc.Pedido p        ON p.IdPedido = pd.IdPedido
    JOIN coc.ProductoMenu pm ON pm.IdProducto = pd.IdProducto
    JOIN coc.CategoriaMenu cm ON cm.IdCategoria = pm.IdCategoria
    WHERE p.Estado = 'ENTREGADO' AND p.FechaEntregado >= @Desde AND p.FechaEntregado < DATEADD(DAY, 1, @Hasta)
    GROUP BY pm.IdProducto, pm.Nombre, cm.Nombre
    ORDER BY Cantidad DESC, Ingreso DESC;
END
GO
-- Indicadores del día para el dashboard
CREATE OR ALTER PROCEDURE rep.sp_ResumenDia @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'REPORTES', 'V';
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE), @Mes DATE = DATEFROMPARTS(YEAR(SYSDATETIME()), MONTH(SYSDATETIME()), 1);
    SELECT @Hoy AS Fecha,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1) AS Habitaciones,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'OCUPADA') AS Ocupadas,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'LIMPIEZA') AS EnLimpieza,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado IN ('PENDIENTE','CONFIRMADA') AND FechaEntrada = @Hoy) AS LlegadasPendientes,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado = 'CHECKIN' AND FechaSalida <= @Hoy) AS SalidasPendientes,
           (SELECT COUNT(*) FROM res.Reserva WHERE Estado = 'PENDIENTE') AS ReservasSinAnticipo,
           (SELECT COUNT(*) FROM coc.Pedido WHERE Estado NOT IN ('ENTREGADO','CANCELADO')) AS PedidosEnCurso,
           (SELECT ISNULL(SUM(IIF(TipoDocumento = 'NC', -Total, Total)), 0) FROM fac.Factura WHERE FechaEmision >= @Mes) AS FacturadoMes,
           (SELECT COUNT(*) FROM fac.Factura WHERE EstadoHacienda IN ('PENDIENTE','ENVIADA')) AS ComprobantesSinRespuesta,
           (SELECT COUNT(*) FROM fac.Factura WHERE EstadoHacienda = 'RECHAZADA') AS ComprobantesRechazados;
END
GO
GRANT EXECUTE ON SCHEMA::rep TO rol_api;
DENY EXECUTE ON rep.sp_ValidarRango TO rol_api;      -- interno: lo llaman los reportes
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 10)
    INSERT dbo.VersionEsquema(Version, Nombre)
    VALUES (10, N'Recepción, facturación, cocina, planilla y reportes');
GO
