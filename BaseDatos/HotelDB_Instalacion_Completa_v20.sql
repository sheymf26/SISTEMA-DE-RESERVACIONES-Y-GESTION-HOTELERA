/* HotelDB — instalación completa, esquema 20 (generado; no editar a mano).
   SOLO para una instalación NUEVA en un servidor sin base HotelDB. Nunca ejecutarlo sobre una base existente:
   para actualizar una base en uso se aplican las migraciones pendientes (ver BaseDatos/Migraciones/INTEGRACION_019_020.md).
   Es la concatenación exacta, en este orden, de los archivos aprobados (011 es solo para el esquema heredado):
     HotelDB_Proyecto.sql                                           SHA-256 e8056ae9187d7421…
     BaseDatos/Migraciones/001_Habitaciones_Fotografias.sql         SHA-256 4a069c832ce756bf…
     BaseDatos/Migraciones/008_Integracion_Backend_Actualizado.sql  SHA-256 fb61ecaa7ae0e74d…
     BaseDatos/Migraciones/009_Bloqueo_Gestion_Habitaciones.sql     SHA-256 5afa21de7638bdfa…
     BaseDatos/Migraciones/010_Recepcion_Cocina_Planilla_Reportes.sql SHA-256 e6f5143c934ed874…
     BaseDatos/Migraciones/012_Ampliacion_Modulos_Hotel.sql         SHA-256 6babe592cb8cf773…
     BaseDatos/Migraciones/013_CheckIn_Pago_Completo.sql            SHA-256 9c38ce14a9226e6e…
     BaseDatos/Migraciones/014_Cancelaciones_Devoluciones.sql       SHA-256 2f2adc9d7c204311…
     BaseDatos/Migraciones/015_Facturacion_Datos_Fiscales.sql       SHA-256 ca0a769c3d597446…
     BaseDatos/Migraciones/016_Centro_Notificaciones.sql            SHA-256 5461e8f362d5b9b4…
     BaseDatos/Migraciones/017_Entrega_Notificaciones_Cocina.sql    SHA-256 a74897e5dcd63e4a…
     BaseDatos/Migraciones/018_Estados_Operativos.sql               SHA-256 dd9c68234e7ca4d3…
     BaseDatos/Migraciones/019_Llave_Digital_Vehiculos.sql          SHA-256 90e3319741a479fe…
     BaseDatos/Migraciones/020_Correcciones_Pruebas_Integrales.sql  SHA-256 30a1f6fcb8888405…
   Ejecutar con: sqlcmd -S <instancia> -E -b -I -f 65001 -i BaseDatos/HotelDB_Instalacion_Completa_v20.sql */

-- =====================================================================
-- Origen: HotelDB_Proyecto.sql
-- =====================================================================
USE master;
GO
-- Intercalación en español: permite guardar tildes y ñ en VARCHAR sin necesitar NVARCHAR
CREATE DATABASE HotelDB COLLATE Modern_Spanish_CI_AS;
GO
-- Lecturas sin bloquear (paneles en tiempo real); las escrituras críticas usan bloqueos explícitos
ALTER DATABASE HotelDB SET READ_COMMITTED_SNAPSHOT ON;
GO
USE HotelDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
/* Criterio de tipos de texto:
   - VARCHAR para todo dato interno (nombres, cédulas, motivos, bitácora, etc.)
   - NVARCHAR SOLO en textos que ve el cliente y se traducen de idioma
     (tipos de habitación, amenidades, menú y el contenido de los correos)          */
CREATE SCHEMA seg;  -- seguridad (usuarios, roles, módulos, tokens)
GO
CREATE SCHEMA hab;  -- edificios, pisos, habitaciones, temporadas, amenidades, tarjetas
GO
CREATE SCHEMA res;  -- clientes, reservas, descuentos, abonos, pagos, cancelaciones
GO
CREATE SCHEMA coc;  -- cocina / servicio a la habitación
GO
CREATE SCHEMA fac;  -- facturación electrónica
GO
CREATE SCHEMA rh;   -- empleados y planilla
GO
CREATE SCHEMA aud;  -- bitácora
GO

-- 1. TABLAS GENERALES

CREATE TABLE dbo.Parametro(
    Clave        VARCHAR(50)   NOT NULL CONSTRAINT PK_Parametro PRIMARY KEY,
    Valor        DECIMAL(18,4) NOT NULL CONSTRAINT CK_Parametro_Valor CHECK (Valor >= 0),
    Descripcion  VARCHAR(200)  NOT NULL
);

-- Máquina de estados: solo se permiten las transiciones registradas aquí
CREATE TABLE dbo.TransicionEstado(
    Entidad       VARCHAR(20) NOT NULL,
    EstadoOrigen  VARCHAR(20) NOT NULL,
    EstadoDestino VARCHAR(20) NOT NULL,
    CONSTRAINT PK_TransicionEstado PRIMARY KEY (Entidad, EstadoOrigen, EstadoDestino),
    CONSTRAINT CK_TransicionEstado CHECK (EstadoOrigen <> EstadoDestino)
);

-- Cola de correos: la BD encola y un servicio del backend los envía
CREATE TABLE dbo.ColaCorreo(
    IdCorreo      BIGINT IDENTITY(1,1) CONSTRAINT PK_ColaCorreo PRIMARY KEY,
    Destinatario  VARCHAR(150)  NOT NULL,
    Asunto        NVARCHAR(200) NOT NULL,     -- se traduce al idioma del cliente
    Cuerpo        NVARCHAR(MAX) NOT NULL,     -- se traduce al idioma del cliente
    Tipo          VARCHAR(30)   NOT NULL,
    IdReferencia  INT NULL,
    Estado        VARCHAR(10)   NOT NULL DEFAULT 'PENDIENTE',
    Intentos      TINYINT       NOT NULL DEFAULT 0,
    FechaCreacion DATETIME2(0)  NOT NULL DEFAULT SYSDATETIME(),
    FechaEnvio    DATETIME2(0)  NULL,
    UltimoError   VARCHAR(500)  NULL,
    CONSTRAINT CK_ColaCorreo_Estado   CHECK (Estado IN ('PENDIENTE','ENVIADO','ERROR')),
    CONSTRAINT CK_ColaCorreo_Intentos CHECK (Intentos <= 10),
    CONSTRAINT CK_ColaCorreo_Tipo     CHECK (Tipo IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA',
                                                      'RESERVA_EXPIRADA','CAMBIO_RESERVA','FACTURA_EMITIDA','FACTURA_ANULADA',
                                                      'ABONO_VENCIDO','RECUPERAR_PASSWORD'))
);

CREATE TABLE aud.Bitacora(
    IdBitacora      BIGINT IDENTITY(1,1) CONSTRAINT PK_Bitacora PRIMARY KEY,
    Tabla           SYSNAME      NOT NULL,
    Operacion       VARCHAR(6)   NOT NULL CONSTRAINT CK_Bitacora_Op CHECK (Operacion IN ('INSERT','UPDATE','DELETE')),
    IdRegistro      INT          NOT NULL,
    DatosAnteriores VARCHAR(MAX) NULL,
    DatosNuevos     VARCHAR(MAX) NULL,
    IdUsuario       INT NULL,                         -- SESSION_CONTEXT('IdUsuario') fijado por el backend
    UsuarioBD       SYSNAME      NOT NULL DEFAULT ORIGINAL_LOGIN(),
    Fecha           DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

/* Persona: datos personales en UN solo lugar.
   Herencia (subtipos 1:1 con la misma llave):
       dbo.Persona ──┬── res.Cliente   (IdCliente  = IdPersona)
                     ├── rh.Empleado   (IdEmpleado = IdPersona)
                     └── seg.Usuario   (IdUsuario  = IdPersona)
   Una misma persona puede ser cliente y empleado a la vez sin duplicar datos. */
CREATE TABLE dbo.Persona(
    IdPersona          INT IDENTITY(1,1) CONSTRAINT PK_Persona PRIMARY KEY,
    TipoIdentificacion VARCHAR(15)  NOT NULL,
    Identificacion     VARCHAR(30)  NOT NULL,
    Nombre             VARCHAR(60)  NOT NULL,
    Apellidos          VARCHAR(100) NOT NULL,
    Correo             VARCHAR(150) NOT NULL CONSTRAINT UQ_Persona_Correo UNIQUE,
    Telefono           VARCHAR(20)  NULL,
    FechaRegistro      DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_Persona_Identificacion UNIQUE (TipoIdentificacion, Identificacion),
    CONSTRAINT CK_Persona_TipoId CHECK (TipoIdentificacion IN ('CEDULA','DIMEX','PASAPORTE')),
    -- Cédula física: 9 dígitos | DIMEX: 11 o 12 dígitos | Pasaporte: alfanumérico
    CONSTRAINT CK_Persona_FormatoId CHECK (
           (TipoIdentificacion = 'CEDULA'    AND LEN(Identificacion) = 9 AND Identificacion NOT LIKE '%[^0-9]%')
        OR (TipoIdentificacion = 'DIMEX'     AND LEN(Identificacion) IN (11, 12) AND Identificacion NOT LIKE '%[^0-9]%')
        OR (TipoIdentificacion = 'PASAPORTE' AND LEN(Identificacion) BETWEEN 5 AND 20 AND Identificacion NOT LIKE '%[^0-9A-Z]%')),
    CONSTRAINT CK_Persona_Correo CHECK (Correo LIKE '%_@_%._%')
);

-- 2. SEGURIDAD

CREATE TABLE seg.Modulo(
    IdModulo INT IDENTITY(1,1) CONSTRAINT PK_Modulo PRIMARY KEY,
    Codigo   VARCHAR(30) NOT NULL CONSTRAINT UQ_Modulo_Codigo UNIQUE,
    Nombre   VARCHAR(60) NOT NULL,
    Activo   BIT NOT NULL DEFAULT 1
);

-- Ámbito: SISTEMA = web de administración (exige ser empleado) | APP = app de clientes (exige ser cliente)
CREATE TABLE seg.Rol(
    IdRol  INT IDENTITY(1,1) CONSTRAINT PK_Rol PRIMARY KEY,
    Codigo VARCHAR(30) NOT NULL CONSTRAINT UQ_Rol_Codigo UNIQUE,
    Nombre VARCHAR(60) NOT NULL,
    Ambito VARCHAR(7)  NOT NULL CONSTRAINT CK_Rol_Ambito CHECK (Ambito IN ('SISTEMA','APP')),
    Activo BIT NOT NULL DEFAULT 1
);

CREATE TABLE seg.RolModulo(
    IdRolModulo INT IDENTITY(1,1) CONSTRAINT PK_RolModulo PRIMARY KEY,
    IdRol       INT NOT NULL CONSTRAINT FK_RolModulo_Rol    REFERENCES seg.Rol(IdRol),
    IdModulo    INT NOT NULL CONSTRAINT FK_RolModulo_Modulo REFERENCES seg.Modulo(IdModulo),
    PuedeVer    BIT NOT NULL DEFAULT 1,
    PuedeCrear  BIT NOT NULL DEFAULT 0,
    PuedeEditar BIT NOT NULL DEFAULT 0,
    PuedeAnular BIT NOT NULL DEFAULT 0,
    CONSTRAINT UQ_RolModulo UNIQUE (IdRol, IdModulo),
    CONSTRAINT CK_RolModulo_Coherente CHECK (PuedeVer = 1 OR (PuedeCrear = 0 AND PuedeEditar = 0 AND PuedeAnular = 0))
);

-- Usuario genérico (app y sistema): lo que puede hacer depende solo de sus roles
CREATE TABLE seg.Usuario(
    IdUsuario           INT NOT NULL CONSTRAINT PK_Usuario PRIMARY KEY
                            CONSTRAINT FK_Usuario_Persona REFERENCES dbo.Persona(IdPersona),
    NombreUsuario       VARCHAR(50)  NOT NULL CONSTRAINT UQ_Usuario_Nombre UNIQUE,
    PasswordHash        VARCHAR(255) NOT NULL,
    SecurityStamp       UNIQUEIDENTIFIER NOT NULL DEFAULT NEWID(),  -- va dentro del JWT; si cambia, el token muere
    IntentosFallidos    TINYINT      NOT NULL DEFAULT 0,
    BloqueadoHasta      DATETIME2(0) NULL,
    DebeCambiarPassword BIT          NOT NULL DEFAULT 0,
    UltimoAcceso        DATETIME2(0) NULL,
    Activo              BIT          NOT NULL DEFAULT 1,
    FechaCreacion       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    -- El login acepta nombre de usuario o correo: un nombre con '@' podría confundirse con el correo de otra persona
    CONSTRAINT CK_Usuario_Nombre CHECK (NombreUsuario NOT LIKE '%@%' AND LEN(NombreUsuario) >= 4),
    -- Impide guardar contraseñas en texto plano: solo acepta BCrypt, Argon2 o ASP.NET Identity
    CONSTRAINT CK_Usuario_Hash CHECK (LEN(PasswordHash) >= 60 AND
        (PasswordHash LIKE '$2[aby]$%' OR PasswordHash LIKE '$argon2%' OR PasswordHash LIKE 'AQAAAA%'))
);

CREATE TABLE seg.UsuarioRol(
    IdUsuarioRol    INT IDENTITY(1,1) CONSTRAINT PK_UsuarioRol PRIMARY KEY,
    IdUsuario       INT NOT NULL CONSTRAINT FK_UsuarioRol_Usuario REFERENCES seg.Usuario(IdUsuario),
    IdRol           INT NOT NULL CONSTRAINT FK_UsuarioRol_Rol     REFERENCES seg.Rol(IdRol),
    FechaAsignacion DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_UsuarioRol UNIQUE (IdUsuario, IdRol)
);

-- Solo se guarda el HASH (SHA-256) del refresh token, nunca el token
CREATE TABLE seg.RefreshToken(
    IdRefreshToken  BIGINT IDENTITY(1,1) CONSTRAINT PK_RefreshToken PRIMARY KEY,
    IdUsuario       INT NOT NULL CONSTRAINT FK_RefreshToken_Usuario REFERENCES seg.Usuario(IdUsuario),
    TokenHash       BINARY(32) NOT NULL CONSTRAINT UQ_RefreshToken_Hash UNIQUE,
    ReemplazadoPor  BINARY(32) NULL,
    Dispositivo     VARCHAR(100) NULL,
    IpOrigen        VARCHAR(45) NULL,
    FechaCreacion   DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    FechaExpiracion DATETIME2(0) NOT NULL,
    FechaRevocacion DATETIME2(0) NULL,
    CONSTRAINT CK_RefreshToken_Exp CHECK (FechaExpiracion > FechaCreacion)
);

-- Una sola tabla y un solo contador para los intentos de la app y del sistema web; Origen solo informa de dónde vino
CREATE TABLE seg.IntentoLogin(
    IdIntento      BIGINT IDENTITY(1,1) CONSTRAINT PK_IntentoLogin PRIMARY KEY,
    LoginIngresado VARCHAR(150) NOT NULL,
    IdUsuario      INT NULL CONSTRAINT FK_IntentoLogin_Usuario REFERENCES seg.Usuario(IdUsuario),
    Origen         VARCHAR(3)   NOT NULL CONSTRAINT CK_IntentoLogin_Origen CHECK (Origen IN ('APP','WEB')),
    Exitoso        BIT NOT NULL,
    IpOrigen       VARCHAR(45) NULL,
    Dispositivo    VARCHAR(100) NULL,
    Fecha          DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

-- "Olvidé mi contraseña": como en los refresh tokens, solo se guarda el SHA-256 del token que viaja en el enlace
CREATE TABLE seg.RecuperacionPassword(
    IdRecuperacion  BIGINT IDENTITY(1,1) CONSTRAINT PK_RecuperacionPassword PRIMARY KEY,
    IdUsuario       INT NOT NULL CONSTRAINT FK_Recuperacion_Usuario REFERENCES seg.Usuario(IdUsuario),
    TokenHash       BINARY(32) NOT NULL CONSTRAINT UQ_Recuperacion_Hash UNIQUE,
    IpOrigen        VARCHAR(45) NULL,
    FechaCreacion   DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    FechaExpiracion DATETIME2(0) NOT NULL,
    FechaUso        DATETIME2(0) NULL,          -- usado o invalidado por una solicitud más nueva
    CONSTRAINT CK_Recuperacion_Exp CHECK (FechaExpiracion > FechaCreacion)
);
CREATE INDEX IX_Recuperacion_Usuario ON seg.RecuperacionPassword(IdUsuario, FechaCreacion);

-- 3. INFRAESTRUCTURA: 4 edificios × 6 pisos × 10 habitaciones

CREATE TABLE hab.Edificio(
    IdEdificio INT IDENTITY(1,1) CONSTRAINT PK_Edificio PRIMARY KEY,
    Numero     TINYINT NOT NULL CONSTRAINT UQ_Edificio_Numero UNIQUE,
    Codigo     CHAR(1) NOT NULL CONSTRAINT UQ_Edificio_Codigo UNIQUE,
    Nombre     VARCHAR(50) NOT NULL,
    CONSTRAINT CK_Edificio_Numero CHECK (Numero BETWEEN 1 AND 4),     -- máximo 4 edificios
    CONSTRAINT CK_Edificio_Codigo CHECK (Codigo LIKE '[A-Z]')
);

CREATE TABLE hab.Piso(
    IdPiso     INT IDENTITY(1,1) CONSTRAINT PK_Piso PRIMARY KEY,
    IdEdificio INT NOT NULL CONSTRAINT FK_Piso_Edificio REFERENCES hab.Edificio(IdEdificio),
    Numero     TINYINT NOT NULL,
    CONSTRAINT UQ_Piso UNIQUE (IdEdificio, Numero),
    CONSTRAINT CK_Piso_Numero CHECK (Numero BETWEEN 1 AND 6)          -- máximo 6 pisos
);

CREATE TABLE hab.TipoHabitacion(
    IdTipoHabitacion   INT IDENTITY(1,1) CONSTRAINT PK_TipoHabitacion PRIMARY KEY,
    Nombre             NVARCHAR(40) NOT NULL CONSTRAINT UQ_TipoHabitacion_Nombre UNIQUE,   -- se traduce
    CapacidadBase      TINYINT NOT NULL,          -- personas incluidas en el precio
    CapacidadMaxima    TINYINT NOT NULL,          -- tope absoluto
    CantidadCamas      TINYINT NOT NULL DEFAULT 1,
    TipoCama           VARCHAR(12) NOT NULL DEFAULT 'INDIVIDUAL',
    MetrosCuadrados    DECIMAL(6,2) NULL,
    PrecioNoche        DECIMAL(12,2) NOT NULL,    -- tarifa base (temporada regular)
    PrecioPersonaExtra DECIMAL(12,2) NOT NULL,    -- por noche, por cada persona sobre la base
    CodigoCabys        CHAR(13) NULL,             -- código CABYS de Hacienda para la factura electrónica
    Descripcion        NVARCHAR(300) NULL,        -- se traduce
    Activo             BIT NOT NULL DEFAULT 1,
    CONSTRAINT CK_TipoHab_Capacidad CHECK (CapacidadBase >= 1 AND CapacidadMaxima >= CapacidadBase AND CapacidadMaxima <= 8),
    CONSTRAINT CK_TipoHab_Precios   CHECK (PrecioNoche > 0 AND PrecioPersonaExtra >= 0),
    CONSTRAINT CK_TipoHab_Camas     CHECK (CantidadCamas BETWEEN 1 AND 4),
    CONSTRAINT CK_TipoHab_TipoCama  CHECK (TipoCama IN ('INDIVIDUAL','MATRIMONIAL','QUEEN','KING')),
    CONSTRAINT CK_TipoHab_M2        CHECK (MetrosCuadrados IS NULL OR MetrosCuadrados > 0),
    CONSTRAINT CK_TipoHab_Cabys     CHECK (CodigoCabys IS NULL OR CodigoCabys NOT LIKE '%[^0-9]%')
);

CREATE TABLE hab.Habitacion(
    IdHabitacion     INT IDENTITY(1,1) CONSTRAINT PK_Habitacion PRIMARY KEY,
    IdPiso           INT NOT NULL CONSTRAINT FK_Habitacion_Piso REFERENCES hab.Piso(IdPiso),
    NumeroEnPiso     TINYINT NOT NULL,
    Codigo           VARCHAR(10) NOT NULL CONSTRAINT UQ_Habitacion_Codigo UNIQUE,   -- ej. B-305
    IdTipoHabitacion INT NOT NULL CONSTRAINT FK_Habitacion_Tipo REFERENCES hab.TipoHabitacion(IdTipoHabitacion),
    Estado           VARCHAR(15) NOT NULL DEFAULT 'DISPONIBLE',
    Activa           BIT NOT NULL DEFAULT 1,
    RowVer           ROWVERSION,
    CONSTRAINT UQ_Habitacion_PisoNumero UNIQUE (IdPiso, NumeroEnPiso),
    CONSTRAINT CK_Habitacion_Numero CHECK (NumeroEnPiso BETWEEN 1 AND 10),          -- máximo 10 por piso
    CONSTRAINT CK_Habitacion_Estado CHECK (Estado IN ('DISPONIBLE','OCUPADA','LIMPIEZA','MANTENIMIENTO','FUERA_SERVICIO'))
);

-- Amenidades: las del tipo aplican a todas sus habitaciones; HabitacionAmenidad agrega extras de una habitación puntual
CREATE TABLE hab.Amenidad(
    IdAmenidad  INT IDENTITY(1,1) CONSTRAINT PK_Amenidad PRIMARY KEY,
    Codigo      VARCHAR(30)   NOT NULL CONSTRAINT UQ_Amenidad_Codigo UNIQUE,
    Nombre      NVARCHAR(60)  NOT NULL,       -- se traduce
    Descripcion NVARCHAR(200) NULL,           -- se traduce
    Activa      BIT NOT NULL DEFAULT 1
);

CREATE TABLE hab.TipoHabitacionAmenidad(
    IdTipoHabitacionAmenidad INT IDENTITY(1,1) CONSTRAINT PK_TipoHabitacionAmenidad PRIMARY KEY,
    IdTipoHabitacion INT NOT NULL CONSTRAINT FK_THA_Tipo     REFERENCES hab.TipoHabitacion(IdTipoHabitacion),
    IdAmenidad       INT NOT NULL CONSTRAINT FK_THA_Amenidad REFERENCES hab.Amenidad(IdAmenidad),
    CONSTRAINT UQ_TipoHabitacionAmenidad UNIQUE (IdTipoHabitacion, IdAmenidad)
);

CREATE TABLE hab.HabitacionAmenidad(
    IdHabitacionAmenidad INT IDENTITY(1,1) CONSTRAINT PK_HabitacionAmenidad PRIMARY KEY,
    IdHabitacion INT NOT NULL CONSTRAINT FK_HA_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
    IdAmenidad   INT NOT NULL CONSTRAINT FK_HA_Amenidad   REFERENCES hab.Amenidad(IdAmenidad),
    CONSTRAINT UQ_HabitacionAmenidad UNIQUE (IdHabitacion, IdAmenidad)
);

/* Temporadas: ajustan la tarifa base de TODAS las habitaciones en un rango de fechas.
   ALTA = recargo (+%), BAJA = rebaja (-%). Las fechas sin temporada usan la tarifa base.
   FechaFin es inclusiva: es la última NOCHE de la temporada. */
CREATE TABLE hab.Temporada(
    IdTemporada      INT IDENTITY(1,1) CONSTRAINT PK_Temporada PRIMARY KEY,
    Nombre           VARCHAR(60) NOT NULL,
    Tipo             VARCHAR(4)  NOT NULL CONSTRAINT CK_Temporada_Tipo CHECK (Tipo IN ('ALTA','BAJA')),
    FechaInicio      DATE NOT NULL,
    FechaFin         DATE NOT NULL,
    PorcentajeAjuste DECIMAL(5,2) NOT NULL,
    Activa           BIT NOT NULL DEFAULT 1,
    CONSTRAINT CK_Temporada_Fechas CHECK (FechaFin >= FechaInicio),
    CONSTRAINT CK_Temporada_Ajuste CHECK (PorcentajeAjuste BETWEEN -90 AND 200 AND
                                          ((Tipo = 'ALTA' AND PorcentajeAjuste > 0) OR (Tipo = 'BAJA' AND PorcentajeAjuste < 0)))
);

CREATE TABLE hab.BloqueoHabitacion(
    IdBloqueo     INT IDENTITY(1,1) CONSTRAINT PK_BloqueoHabitacion PRIMARY KEY,
    IdHabitacion  INT NOT NULL CONSTRAINT FK_Bloqueo_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
    FechaDesde    DATE NOT NULL,
    FechaHasta    DATE NOT NULL,
    Motivo        VARCHAR(200) NOT NULL,
    Activo        BIT NOT NULL DEFAULT 1,
    CreadoPor     INT NULL CONSTRAINT FK_Bloqueo_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaCreacion DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT CK_Bloqueo_Fechas CHECK (FechaHasta > FechaDesde)
);

-- 4. CLIENTES Y RESERVAS

-- Subtipo de Persona: solo guarda lo propio del cliente
CREATE TABLE res.Cliente(
    IdCliente           INT NOT NULL CONSTRAINT PK_Cliente PRIMARY KEY
                            CONSTRAINT FK_Cliente_Persona REFERENCES dbo.Persona(IdPersona),
    EstadiasCompletadas INT NOT NULL DEFAULT 0 CONSTRAINT CK_Cliente_Estadias CHECK (EstadiasCompletadas >= 0),
    EsFrecuente         BIT NOT NULL DEFAULT 0,
    Activo              BIT NOT NULL DEFAULT 1,
    FechaRegistro       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);

-- Tramos: se aplica el de mayor HorasMinimas que se cumpla, % sobre lo PAGADO (anticipo)
CREATE TABLE res.PoliticaCancelacion(
    IdPolitica             INT IDENTITY(1,1) CONSTRAINT PK_PoliticaCancelacion PRIMARY KEY,
    Nombre                 VARCHAR(80) NOT NULL,
    HorasMinimas           INT NOT NULL CONSTRAINT CK_Politica_Horas CHECK (HorasMinimas >= 0),
    PorcentajePenalizacion DECIMAL(5,2) NOT NULL CONSTRAINT CK_Politica_Pct CHECK (PorcentajePenalizacion BETWEEN 0 AND 100),
    Activa                 BIT NOT NULL DEFAULT 1
);
CREATE UNIQUE INDEX UX_Politica_Horas ON res.PoliticaCancelacion(HorasMinimas) WHERE Activa = 1;

/* Descuentos generales (catálogo). Reglas:
   - NO son acumulables: una reservación tiene a lo sumo UN descuento (se aplica el que más beneficia en hospedaje)
   - Clase PROMOCION se usa con código; CLIENTE_FRECUENTE se aplica solo; CORTESIA la aplica el personal
   - Un descuento ya usado no cambia sus condiciones: se desactiva y se crea otro
   - Los usos se cuentan sobre reservaciones vigentes (las canceladas o expiradas liberan el uso) */
CREATE TABLE res.Descuento(
    IdDescuento  INT IDENTITY(1,1) CONSTRAINT PK_Descuento PRIMARY KEY,
    Codigo       VARCHAR(30) NULL,
    Nombre       VARCHAR(80) NOT NULL,
    Clase        VARCHAR(17) NOT NULL,
    Tipo         VARCHAR(10) NOT NULL,
    Valor        DECIMAL(12,2) NOT NULL,
    AplicaA      VARCHAR(19) NOT NULL,
    FechaInicio  DATE NULL,                 -- vigencia según la fecha de entrada de la reservación
    FechaFin     DATE NULL,
    IdTemporada  INT NULL CONSTRAINT FK_Descuento_Temporada REFERENCES hab.Temporada(IdTemporada),
    MinNoches    TINYINT NULL,
    UsosMaximos  INT NULL,
    Activo       BIT NOT NULL DEFAULT 1,
    FechaCreacion DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT CK_Descuento_Clase   CHECK (Clase IN ('PROMOCION','CLIENTE_FRECUENTE','CORTESIA')),
    CONSTRAINT CK_Descuento_Tipo    CHECK (Tipo IN ('PORCENTAJE','MONTO')),
    CONSTRAINT CK_Descuento_Valor   CHECK (Valor > 0 AND (Tipo = 'MONTO' OR Valor <= 100)),
    CONSTRAINT CK_Descuento_AplicaA CHECK (AplicaA IN ('HOSPEDAJE','SERVICIO_HABITACION','TODO')),
    CONSTRAINT CK_Descuento_Fechas  CHECK (FechaInicio IS NULL OR FechaFin IS NULL OR FechaFin >= FechaInicio),
    CONSTRAINT CK_Descuento_Usos    CHECK (UsosMaximos IS NULL OR UsosMaximos > 0),
    CONSTRAINT CK_Descuento_Codigo  CHECK ((Clase = 'PROMOCION' AND Codigo IS NOT NULL) OR (Clase <> 'PROMOCION' AND Codigo IS NULL))
);
CREATE UNIQUE INDEX UX_Descuento_Codigo ON res.Descuento(Codigo) WHERE Codigo IS NOT NULL;

CREATE TABLE res.Reserva(
    IdReserva           INT IDENTITY(1,1) CONSTRAINT PK_Reserva PRIMARY KEY,
    CodigoReserva       AS ('RES-' + RIGHT('0000000' + CAST(IdReserva AS VARCHAR(10)), 7)) PERSISTED,
    IdCliente           INT NOT NULL CONSTRAINT FK_Reserva_Cliente REFERENCES res.Cliente(IdCliente),
    FechaEntrada        DATE NOT NULL,
    FechaSalida         DATE NOT NULL,
    Estado              VARCHAR(12) NOT NULL DEFAULT 'PENDIENTE',
    Canal               VARCHAR(10) NOT NULL,
    IdDescuento         INT NULL CONSTRAINT FK_Reserva_Descuento REFERENCES res.Descuento(IdDescuento),
    Subtotal            DECIMAL(12,2) NOT NULL DEFAULT 0,   -- hospedaje (ya con el ajuste de temporada)
    MontoDescuento      DECIMAL(12,2) NOT NULL DEFAULT 0,   -- descuento sobre el hospedaje
    MontoImpuesto       DECIMAL(12,2) NOT NULL DEFAULT 0,
    Total               DECIMAL(12,2) NOT NULL DEFAULT 0,
    PorcentajeAnticipo  DECIMAL(5,2)  NOT NULL,
    AnticipoRequerido   DECIMAL(12,2) NOT NULL DEFAULT 0,
    MontoPagado         DECIMAL(12,2) NOT NULL DEFAULT 0,   -- neto (pagos - reembolsos), lo mantiene un trigger
    SaldoAnticipo       AS (CASE WHEN AnticipoRequerido > MontoPagado THEN AnticipoRequerido - MontoPagado ELSE 0 END),
    SaldoTotal          AS (CASE WHEN Total > MontoPagado THEN Total - MontoPagado ELSE 0 END),
    FechaExpiracion     DATETIME2(0) NULL,                  -- límite para pagar el anticipo
    Observaciones       VARCHAR(500) NULL,
    CreadoPor           INT NULL CONSTRAINT FK_Reserva_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaCreacion       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    FechaModificacion   DATETIME2(0) NULL,
    RowVer              ROWVERSION,
    CONSTRAINT CK_Reserva_Fechas     CHECK (FechaSalida > FechaEntrada),
    CONSTRAINT CK_Reserva_MaxNoches  CHECK (DATEDIFF(DAY, FechaEntrada, FechaSalida) <= 60),
    CONSTRAINT CK_Reserva_Estado     CHECK (Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT','CANCELADA','EXPIRADA','NO_SHOW')),
    CONSTRAINT CK_Reserva_Canal      CHECK (Canal IN ('WEB','APP','RECEPCION')),
    CONSTRAINT CK_Reserva_Montos     CHECK (Subtotal >= 0 AND MontoDescuento >= 0 AND MontoDescuento <= Subtotal AND MontoImpuesto >= 0
                                            AND Total >= 0 AND AnticipoRequerido >= 0 AND AnticipoRequerido <= Total AND MontoPagado >= 0),
    CONSTRAINT CK_Reserva_Pct        CHECK (PorcentajeAnticipo BETWEEN 0 AND 100),
    CONSTRAINT CK_Reserva_Expiracion CHECK (Estado <> 'PENDIENTE' OR FechaExpiracion IS NOT NULL)
);

-- Una reservación puede tener varias habitaciones; cada cambio de habitación/ocupación genera una línea nueva
CREATE TABLE res.ReservaHabitacion(
    IdReservaHabitacion INT IDENTITY(1,1) CONSTRAINT PK_ReservaHabitacion PRIMARY KEY,
    IdReserva           INT NOT NULL CONSTRAINT FK_RH_Reserva    REFERENCES res.Reserva(IdReserva),
    IdHabitacion        INT NOT NULL CONSTRAINT FK_RH_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
    FechaDesde          DATE NOT NULL,
    FechaHasta          DATE NOT NULL,
    Adultos             TINYINT NOT NULL,
    Ninos               TINYINT NOT NULL DEFAULT 0,
    CapacidadBase       TINYINT NOT NULL,          -- copia del tipo al momento de reservar
    PrecioNoche         DECIMAL(12,2) NOT NULL,    -- tarifa BASE pactada (no cambia si cambia la tarifa)
    PrecioPersonaExtra  DECIMAL(12,2) NOT NULL,
    Noches        AS (DATEDIFF(DAY, FechaDesde, FechaHasta)) PERSISTED,
    PersonasExtra AS (CASE WHEN Adultos + Ninos > CapacidadBase THEN Adultos + Ninos - CapacidadBase ELSE 0 END) PERSISTED,
    MontoTotal          DECIMAL(12,2) NOT NULL DEFAULT 0,   -- suma de sus noches (con temporada); lo calcula res.sp_RecalcularReserva
    Estado              VARCHAR(10) NOT NULL DEFAULT 'ACTIVA',
    IdReservaHabitacionOrigen INT NULL CONSTRAINT FK_RH_Origen REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    MotivoCambio        VARCHAR(200) NULL,
    FechaCreacion       DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT CK_RH_Fechas   CHECK (FechaHasta > FechaDesde),
    CONSTRAINT CK_RH_Personas CHECK (Adultos >= 1 AND Adultos + Ninos <= 8),
    CONSTRAINT CK_RH_Precios  CHECK (PrecioNoche >= 0 AND PrecioPersonaExtra >= 0 AND MontoTotal >= 0),
    CONSTRAINT CK_RH_Estado   CHECK (Estado IN ('ACTIVA','CAMBIADA','CANCELADA','FINALIZADA'))
);

/* Precio pactado NOCHE POR NOCHE (resuelve estadías que cruzan de temporada baja a alta).
   Se congela al reservar: si luego cambia una temporada, las reservas hechas no cambian.
   Al acortar una línea sus noches sobrantes se ignoran; una línea nueva (cambio de habitación u ocupación)
   hereda el % de temporada pactado en la línea de origen. */
CREATE TABLE res.ReservaHabitacionNoche(
    IdNoche             BIGINT IDENTITY(1,1) CONSTRAINT PK_ReservaHabitacionNoche PRIMARY KEY,
    IdReservaHabitacion INT  NOT NULL CONSTRAINT FK_Noche_RH REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    Fecha               DATE NOT NULL,
    IdTemporada         INT  NULL CONSTRAINT FK_Noche_Temporada REFERENCES hab.Temporada(IdTemporada),
    PorcentajeAjuste    DECIMAL(5,2)  NOT NULL DEFAULT 0,
    PrecioNoche         DECIMAL(12,2) NOT NULL,      -- ya ajustado por temporada
    PrecioPersonaExtra  DECIMAL(12,2) NOT NULL,      -- ya ajustado por temporada
    CONSTRAINT UQ_Noche UNIQUE (IdReservaHabitacion, Fecha),
    CONSTRAINT CK_Noche_Precios CHECK (PrecioNoche >= 0 AND PrecioPersonaExtra >= 0)
);

CREATE TABLE res.Huesped(
    IdHuesped           INT IDENTITY(1,1) CONSTRAINT PK_Huesped PRIMARY KEY,
    IdReservaHabitacion INT NOT NULL CONSTRAINT FK_Huesped_RH REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    NombreCompleto      VARCHAR(120) NOT NULL,
    TipoIdentificacion  VARCHAR(15) NULL,
    Identificacion      VARCHAR(30) NULL,
    EsMenor             BIT NOT NULL DEFAULT 0,
    CONSTRAINT CK_Huesped_TipoId CHECK (TipoIdentificacion IS NULL OR TipoIdentificacion IN ('CEDULA','DIMEX','PASAPORTE')),
    CONSTRAINT CK_Huesped_Id     CHECK ((TipoIdentificacion IS NULL AND Identificacion IS NULL)
                                     OR (TipoIdentificacion IS NOT NULL AND Identificacion IS NOT NULL))
);

/* Plan de abonos de una reservación (cuotas). Se arma con los parámetros:
   PCT_ANTICIPO (cuota 1), CANTIDAD_MAX_ABONOS, PCT_ABONO_MINIMO y DIAS_LIMITE_SALDO.
   Los pagos se aplican a las cuotas en orden (FIFO): MontoPagado de cada cuota se deriva de res.Reserva.MontoPagado,
   por eso un pago anulado o un reembolso se reflejan solos. */
CREATE TABLE res.Abono(
    IdAbono         INT IDENTITY(1,1) CONSTRAINT PK_Abono PRIMARY KEY,
    IdReserva       INT NOT NULL CONSTRAINT FK_Abono_Reserva REFERENCES res.Reserva(IdReserva),
    Numero          TINYINT NOT NULL,
    Concepto        VARCHAR(8) NOT NULL CONSTRAINT CK_Abono_Concepto CHECK (Concepto IN ('ANTICIPO','ABONO','SALDO')),
    MontoProgramado DECIMAL(12,2) NOT NULL,
    MontoPagado     DECIMAL(12,2) NOT NULL DEFAULT 0,
    SaldoPendiente  AS (CAST(MontoProgramado - MontoPagado AS DECIMAL(12,2))),
    FechaLimite     DATETIME2(0) NOT NULL,
    Estado          VARCHAR(9) NOT NULL DEFAULT 'PENDIENTE',
    FechaPago       DATETIME2(0) NULL,
    CONSTRAINT UQ_Abono_Numero  UNIQUE (IdReserva, Numero),
    CONSTRAINT CK_Abono_Montos  CHECK (MontoProgramado > 0 AND MontoPagado >= 0 AND MontoPagado <= MontoProgramado),
    CONSTRAINT CK_Abono_Estado  CHECK (Estado IN ('PENDIENTE','PAGADO','VENCIDO','ANULADO')),
    CONSTRAINT CK_Abono_Pagado  CHECK (Estado <> 'PAGADO' OR (MontoPagado = MontoProgramado AND FechaPago IS NOT NULL))
);

CREATE TABLE res.Pago(
    IdPago         INT IDENTITY(1,1) CONSTRAINT PK_Pago PRIMARY KEY,
    IdReserva      INT NOT NULL CONSTRAINT FK_Pago_Reserva REFERENCES res.Reserva(IdReserva),
    IdFactura      INT NULL,      -- FK se agrega después de crear fac.Factura
    TipoMovimiento VARCHAR(12) NOT NULL,
    Metodo         VARCHAR(15) NOT NULL,
    Monto          DECIMAL(12,2) NOT NULL,
    Referencia     VARCHAR(50) NULL,        -- número de autorización, NUNCA el número de tarjeta
    Anulado        BIT NOT NULL DEFAULT 0,
    RegistradoPor  INT NULL CONSTRAINT FK_Pago_Usuario REFERENCES seg.Usuario(IdUsuario),
    Fecha          DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    MotivoAnulacion VARCHAR(200) NULL,       -- un pago no se borra ni se edita: se anula (res.sp_AnularPago)
    FechaAnulacion  DATETIME2(0) NULL,
    AnuladoPor      INT NULL CONSTRAINT FK_Pago_Anulador REFERENCES seg.Usuario(IdUsuario),
    CONSTRAINT CK_Pago_Anulacion CHECK ((Anulado = 0 AND MotivoAnulacion IS NULL AND FechaAnulacion IS NULL)
                                     OR (Anulado = 1 AND MotivoAnulacion IS NOT NULL AND FechaAnulacion IS NOT NULL)),
    CONSTRAINT CK_Pago_Tipo   CHECK (TipoMovimiento IN ('ANTICIPO','ABONO','PAGO_FINAL','REEMBOLSO')),
    CONSTRAINT CK_Pago_Metodo CHECK (Metodo IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE')),
    CONSTRAINT CK_Pago_Monto  CHECK (Monto > 0),
    -- Rechaza referencias con 13+ dígitos seguidos (parecen números de tarjeta)
    CONSTRAINT CK_Pago_SinTarjeta CHECK (Referencia IS NULL OR Referencia NOT LIKE
        '%[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]%')
);

CREATE TABLE res.Cancelacion(
    IdCancelacion       INT IDENTITY(1,1) CONSTRAINT PK_Cancelacion PRIMARY KEY,
    IdReserva           INT NOT NULL CONSTRAINT UQ_Cancelacion_Reserva UNIQUE
                            CONSTRAINT FK_Cancelacion_Reserva REFERENCES res.Reserva(IdReserva),
    FechaCancelacion    DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    HorasAntelacion     INT NOT NULL,
    IdPolitica          INT NULL CONSTRAINT FK_Cancelacion_Politica REFERENCES res.PoliticaCancelacion(IdPolitica),
    PorcentajePolitica  DECIMAL(5,2) NOT NULL,
    EraClienteFrecuente BIT NOT NULL,
    PorcentajeAplicado  DECIMAL(5,2) NOT NULL,
    MontoPagado         DECIMAL(12,2) NOT NULL,
    MontoRetenido       DECIMAL(12,2) NOT NULL,
    MontoReembolso      DECIMAL(12,2) NOT NULL,
    Motivo              VARCHAR(300) NOT NULL,
    CanceladoPor        INT NULL CONSTRAINT FK_Cancelacion_Usuario REFERENCES seg.Usuario(IdUsuario),
    CONSTRAINT CK_Cancelacion_Montos CHECK (MontoRetenido >= 0 AND MontoReembolso >= 0 AND MontoRetenido + MontoReembolso = MontoPagado),
    CONSTRAINT CK_Cancelacion_Pct    CHECK (PorcentajeAplicado <= PorcentajePolitica)
);


  -- 5. TARJETA DE HABITACIÓN / QR

CREATE TABLE hab.TarjetaHabitacion(
    IdTarjeta           INT IDENTITY(1,1) CONSTRAINT PK_Tarjeta PRIMARY KEY,
    IdReservaHabitacion INT NOT NULL CONSTRAINT FK_Tarjeta_RH  REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    IdHabitacion        INT NOT NULL CONSTRAINT FK_Tarjeta_Hab REFERENCES hab.Habitacion(IdHabitacion),
    CodigoTarjeta       VARCHAR(20) NOT NULL CONSTRAINT UQ_Tarjeta_Codigo UNIQUE,   -- impreso en la tarjeta física
    TokenQRHash         BINARY(32)  NOT NULL CONSTRAINT UQ_Tarjeta_Token  UNIQUE,   -- SHA-256 del token del QR
    ValidaDesde         DATETIME2(0) NOT NULL,
    ValidaHasta         DATETIME2(0) NOT NULL,
    Estado              VARCHAR(10) NOT NULL DEFAULT 'ACTIVA',
    EmitidaPor          INT NULL CONSTRAINT FK_Tarjeta_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaEmision        DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    FechaRevocacion     DATETIME2(0) NULL,
    CONSTRAINT CK_Tarjeta_Vigencia CHECK (ValidaHasta > ValidaDesde),
    CONSTRAINT CK_Tarjeta_Estado   CHECK (Estado IN ('ACTIVA','REVOCADA','EXPIRADA'))
);

CREATE TABLE hab.AccesoHabitacion(
    IdAcceso     BIGINT IDENTITY(1,1) CONSTRAINT PK_Acceso PRIMARY KEY,
    IdTarjeta    INT NULL CONSTRAINT FK_Acceso_Tarjeta REFERENCES hab.TarjetaHabitacion(IdTarjeta),
    IdHabitacion INT NOT NULL CONSTRAINT FK_Acceso_Hab REFERENCES hab.Habitacion(IdHabitacion),
    Medio        VARCHAR(10) NOT NULL CONSTRAINT CK_Acceso_Medio CHECK (Medio IN ('QR','TARJETA')),
    Permitido    BIT NOT NULL,
    Motivo       VARCHAR(100) NULL,
    Fecha        DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);


  -- 6. COCINA / SERVICIO A LA HABITACIÓN

CREATE TABLE coc.CategoriaMenu(
    IdCategoria INT IDENTITY(1,1) CONSTRAINT PK_CategoriaMenu PRIMARY KEY,
    Nombre      NVARCHAR(50) NOT NULL CONSTRAINT UQ_CategoriaMenu UNIQUE,   -- se traduce
    Activa      BIT NOT NULL DEFAULT 1
);

CREATE TABLE coc.ProductoMenu(
    IdProducto         INT IDENTITY(1,1) CONSTRAINT PK_ProductoMenu PRIMARY KEY,
    IdCategoria        INT NOT NULL CONSTRAINT FK_Producto_Categoria REFERENCES coc.CategoriaMenu(IdCategoria),
    Nombre             NVARCHAR(80) NOT NULL CONSTRAINT UQ_ProductoMenu UNIQUE,   -- se traduce
    Descripcion        NVARCHAR(300) NULL,                                       -- se traduce
    Precio             DECIMAL(12,2) NOT NULL CONSTRAINT CK_Producto_Precio CHECK (Precio > 0),
    MinutosPreparacion TINYINT NOT NULL CONSTRAINT CK_Producto_Min CHECK (MinutosPreparacion BETWEEN 1 AND 180),
    Stock              INT NULL CONSTRAINT CK_Producto_Stock CHECK (Stock IS NULL OR Stock >= 0),  -- NULL = sin control
    CodigoCabys        CHAR(13) NULL CONSTRAINT CK_Producto_Cabys CHECK (CodigoCabys IS NULL OR CodigoCabys NOT LIKE '%[^0-9]%'),
    Disponible         BIT NOT NULL DEFAULT 1,
    RowVer             ROWVERSION
);

CREATE TABLE coc.Pedido(
    IdPedido            INT IDENTITY(1,1) CONSTRAINT PK_Pedido PRIMARY KEY,
    IdReservaHabitacion INT NOT NULL CONSTRAINT FK_Pedido_RH  REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    IdHabitacion        INT NOT NULL CONSTRAINT FK_Pedido_Hab REFERENCES hab.Habitacion(IdHabitacion),
    Estado              VARCHAR(15) NOT NULL DEFAULT 'PENDIENTE',
    Subtotal            DECIMAL(12,2) NOT NULL DEFAULT 0,
    CargoServicio       DECIMAL(12,2) NOT NULL DEFAULT 0,
    Impuesto            DECIMAL(12,2) NOT NULL DEFAULT 0,
    Total AS (Subtotal + CargoServicio + Impuesto) PERSISTED,
    MinPreparacionEst   SMALLINT NOT NULL DEFAULT 0,
    MinEmpaqueEst       SMALLINT NOT NULL DEFAULT 0,
    MinEntregaEst       SMALLINT NOT NULL DEFAULT 0,
    Notas               VARCHAR(300) NULL,
    FechaPedido         DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    FechaConfirmado     DATETIME2(0) NULL,
    FechaPreparacion    DATETIME2(0) NULL,
    FechaEmpaquetado    DATETIME2(0) NULL,
    FechaEnCamino       DATETIME2(0) NULL,
    FechaEntregado      DATETIME2(0) NULL,
    FechaCancelado      DATETIME2(0) NULL,
    MotivoCancelacion   VARCHAR(200) NULL,
    IdUsuarioCocina     INT NULL CONSTRAINT FK_Pedido_Cocina  REFERENCES seg.Usuario(IdUsuario),
    IdUsuarioEntrega    INT NULL CONSTRAINT FK_Pedido_Entrega REFERENCES seg.Usuario(IdUsuario),
    Facturado           BIT NOT NULL DEFAULT 0,
    RowVer              ROWVERSION,
    CONSTRAINT CK_Pedido_Estado    CHECK (Estado IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION','EMPAQUETADO','EN_CAMINO','ENTREGADO','CANCELADO')),
    CONSTRAINT CK_Pedido_Montos    CHECK (Subtotal >= 0 AND CargoServicio >= 0 AND Impuesto >= 0),
    CONSTRAINT CK_Pedido_Cancel    CHECK (Estado <> 'CANCELADO' OR MotivoCancelacion IS NOT NULL),
    CONSTRAINT CK_Pedido_Facturado CHECK (Facturado = 0 OR Estado = 'ENTREGADO')
);

CREATE TABLE coc.PedidoDetalle(
    IdPedidoDetalle INT IDENTITY(1,1) CONSTRAINT PK_PedidoDetalle PRIMARY KEY,
    IdPedido        INT NOT NULL CONSTRAINT FK_PD_Pedido   REFERENCES coc.Pedido(IdPedido),
    IdProducto      INT NOT NULL CONSTRAINT FK_PD_Producto REFERENCES coc.ProductoMenu(IdProducto),
    Cantidad        SMALLINT NOT NULL CONSTRAINT CK_PD_Cantidad CHECK (Cantidad BETWEEN 1 AND 50),
    PrecioUnitario  DECIMAL(12,2) NOT NULL CONSTRAINT CK_PD_Precio CHECK (PrecioUnitario > 0),
    Subtotal AS (CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) PERSISTED,
    Notas           VARCHAR(150) NULL,
    CONSTRAINT UQ_PedidoDetalle UNIQUE (IdPedido, IdProducto)
);

CREATE TABLE coc.PedidoHistorial(
    IdHistorial    BIGINT IDENTITY(1,1) CONSTRAINT PK_PedidoHistorial PRIMARY KEY,
    IdPedido       INT NOT NULL CONSTRAINT FK_PH_Pedido REFERENCES coc.Pedido(IdPedido),
    EstadoAnterior VARCHAR(15) NULL,
    EstadoNuevo    VARCHAR(15) NOT NULL,
    IdUsuario      INT NULL,
    Fecha          DATETIME2(0) NOT NULL DEFAULT SYSDATETIME()
);


 -- 7. FACTURACIÓN ELECTRÓNICA

-- Consecutivo sin huecos por tipo de comprobante (se reserva dentro de la transacción que emite)
CREATE TABLE fac.ConsecutivoDocumento(
    TipoDocumento VARCHAR(2) NOT NULL CONSTRAINT PK_ConsecutivoDocumento PRIMARY KEY
                      CONSTRAINT CK_Consecutivo_Tipo CHECK (TipoDocumento IN ('FE','TE','NC')),
    Ultimo        BIGINT NOT NULL DEFAULT 0 CONSTRAINT CK_Consecutivo_Ultimo CHECK (Ultimo BETWEEN 0 AND 9999999999)
);

/* Comprobante electrónico:
   - FE = factura electrónica (receptor con cédula o DIMEX) | TE = tiquete electrónico (receptor con pasaporte)
   - NC = nota de crédito: la ÚNICA forma de anular un comprobante (Hacienda no permite borrar ni editar)
   - Los datos del receptor se copian al emitir: si la persona cambia luego, el comprobante no cambia
   - Los XML se guardan como VARBINARY para conservar los bytes exactos de la firma digital */
CREATE TABLE fac.Factura(
    IdFactura             INT IDENTITY(1,1) CONSTRAINT PK_Factura PRIMARY KEY,
    NumeroFactura         AS ('FAC-' + RIGHT('00000000' + CAST(IdFactura AS VARCHAR(10)), 8)) PERSISTED,  -- número interno
    TipoDocumento         VARCHAR(2)  NOT NULL CONSTRAINT CK_Factura_TipoDoc CHECK (TipoDocumento IN ('FE','TE','NC')),
    Consecutivo           CHAR(20)    NOT NULL CONSTRAINT UQ_Factura_Consecutivo UNIQUE,
    Clave                 CHAR(50)    NOT NULL CONSTRAINT UQ_Factura_Clave UNIQUE,
    CodigoActividad       CHAR(6)     NOT NULL,
    CondicionVenta        CHAR(2)     NOT NULL DEFAULT '01',     -- 01 contado, 02 crédito
    MedioPago             CHAR(2)     NULL,                      -- 01 efectivo, 02 tarjeta, 04 transferencia, 06 SINPE Móvil
    Moneda                CHAR(3)     NOT NULL DEFAULT 'CRC',
    TipoCambio            DECIMAL(18,5) NOT NULL DEFAULT 1,
    IdReserva             INT NOT NULL CONSTRAINT FK_Factura_Reserva REFERENCES res.Reserva(IdReserva),
    IdCliente             INT NOT NULL CONSTRAINT FK_Factura_Cliente REFERENCES res.Cliente(IdCliente),
    ReceptorNombre        VARCHAR(160) NOT NULL,
    ReceptorTipoId        VARCHAR(15)  NOT NULL,
    ReceptorIdentificacion VARCHAR(30) NOT NULL,
    ReceptorCorreo        VARCHAR(150) NOT NULL,
    TipoFactura           VARCHAR(12) NOT NULL CONSTRAINT CK_Factura_Tipo CHECK (TipoFactura IN ('ESTADIA','PENALIZACION')),
    IdFacturaReferencia   INT NULL CONSTRAINT FK_Factura_Referencia REFERENCES fac.Factura(IdFactura),
    CodigoReferencia      CHAR(2) NULL,                          -- 01 = anula documento de referencia
    RazonReferencia       VARCHAR(180) NULL,
    FechaEmision          DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    Subtotal              DECIMAL(12,2) NOT NULL,
    Descuento             DECIMAL(12,2) NOT NULL DEFAULT 0,
    Impuesto              DECIMAL(12,2) NOT NULL DEFAULT 0,
    Total                 DECIMAL(12,2) NOT NULL,
    Estado                VARCHAR(10) NOT NULL DEFAULT 'EMITIDA',
    EmitidaPor            INT NULL CONSTRAINT FK_Factura_Emisor  REFERENCES seg.Usuario(IdUsuario),
    MotivoAnulacion       VARCHAR(300) NULL,
    FechaAnulacion        DATETIME2(0) NULL,
    AnuladaPor            INT NULL CONSTRAINT FK_Factura_Anulador REFERENCES seg.Usuario(IdUsuario),
    EstadoHacienda        VARCHAR(10) NOT NULL DEFAULT 'PENDIENTE',
    XmlComprobante        VARBINARY(MAX) NULL,                   -- XML firmado enviado a Hacienda
    XmlRespuesta          VARBINARY(MAX) NULL,                   -- mensaje de respuesta de Hacienda
    MensajeHacienda       VARCHAR(500) NULL,
    FechaEnvioHacienda    DATETIME2(0) NULL,
    FechaRespuestaHacienda DATETIME2(0) NULL,
    CONSTRAINT CK_Factura_Estado    CHECK (Estado IN ('EMITIDA','PAGADA','ANULADA')),
    CONSTRAINT CK_Factura_EstadoMH  CHECK (EstadoHacienda IN ('PENDIENTE','ENVIADA','ACEPTADA','RECHAZADA')),
    CONSTRAINT CK_Factura_Condicion CHECK (CondicionVenta IN ('01','02')),
    CONSTRAINT CK_Factura_MedioPago CHECK (MedioPago IS NULL OR MedioPago IN ('01','02','04','06')),
    CONSTRAINT CK_Factura_Moneda    CHECK (Moneda IN ('CRC','USD') AND TipoCambio > 0 AND (Moneda <> 'CRC' OR TipoCambio = 1)),
    CONSTRAINT CK_Factura_Numeros   CHECK (Consecutivo NOT LIKE '%[^0-9]%' AND Clave NOT LIKE '%[^0-9]%' AND CodigoActividad NOT LIKE '%[^0-9]%'),
    CONSTRAINT CK_Factura_NC        CHECK ((TipoDocumento = 'NC' AND IdFacturaReferencia IS NOT NULL AND CodigoReferencia IS NOT NULL AND RazonReferencia IS NOT NULL)
                                        OR (TipoDocumento <> 'NC' AND IdFacturaReferencia IS NULL AND CodigoReferencia IS NULL)),
    CONSTRAINT CK_Factura_NCEstado  CHECK (TipoDocumento <> 'NC' OR Estado = 'EMITIDA'),
    CONSTRAINT CK_Factura_Montos    CHECK (Subtotal >= 0 AND Descuento >= 0 AND Descuento <= Subtotal AND Impuesto >= 0
                                           AND Total = Subtotal - Descuento + Impuesto),
    CONSTRAINT CK_Factura_Anulada   CHECK (Estado <> 'ANULADA' OR (MotivoAnulacion IS NOT NULL AND FechaAnulacion IS NOT NULL)),
    CONSTRAINT CK_Factura_Enviada   CHECK (EstadoHacienda = 'PENDIENTE' OR (XmlComprobante IS NOT NULL AND FechaEnvioHacienda IS NOT NULL))
);
-- Nunca dos comprobantes vigentes para la misma reservación (evita doble cobro); las notas de crédito no cuentan
CREATE UNIQUE INDEX UX_Factura_ReservaVigente ON fac.Factura(IdReserva) WHERE Estado <> 'ANULADA' AND TipoDocumento <> 'NC';
-- Un comprobante se anula con UNA sola nota de crédito
CREATE UNIQUE INDEX UX_Factura_NC ON fac.Factura(IdFacturaReferencia) WHERE IdFacturaReferencia IS NOT NULL;

/* Línea del comprobante (estructura de LineaDetalle de Hacienda):
   MontoTotal = Cantidad × Precio | SubTotal = MontoTotal - Descuento | TotalLinea = SubTotal + Impuesto
   Los montos derivados son columnas calculadas: no pueden quedar descuadrados. */
CREATE TABLE fac.FacturaDetalle(
    IdFacturaDetalle    INT IDENTITY(1,1) CONSTRAINT PK_FacturaDetalle PRIMARY KEY,
    IdFactura           INT NOT NULL CONSTRAINT FK_FD_Factura REFERENCES fac.Factura(IdFactura),
    NumeroLinea         SMALLINT NOT NULL,
    TipoLinea           VARCHAR(20) NOT NULL,
    CodigoCabys         CHAR(13) NULL,
    Descripcion         VARCHAR(200) NOT NULL,
    Cantidad            DECIMAL(10,2) NOT NULL CONSTRAINT CK_FD_Cantidad CHECK (Cantidad > 0),
    UnidadMedida        VARCHAR(10) NOT NULL DEFAULT 'Unid',
    PrecioUnitario      DECIMAL(12,2) NOT NULL CONSTRAINT CK_FD_Precio CHECK (PrecioUnitario >= 0),
    MontoTotal    AS (CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) PERSISTED,
    IdDescuento         INT NULL CONSTRAINT FK_FD_Descuento REFERENCES res.Descuento(IdDescuento),
    PorcentajeDescuento DECIMAL(5,2)  NOT NULL DEFAULT 0,
    MontoDescuento      DECIMAL(12,2) NOT NULL DEFAULT 0,
    NaturalezaDescuento VARCHAR(80) NULL,
    SubTotal      AS (CAST(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento AS DECIMAL(12,2))) PERSISTED,
    PorcentajeImpuesto  DECIMAL(5,2) NOT NULL DEFAULT 0,
    MontoImpuesto AS (CAST(ROUND((CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento) * PorcentajeImpuesto / 100, 2) AS DECIMAL(12,2))) PERSISTED,
    TotalLinea    AS (CAST(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento
                         + ROUND((CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento) * PorcentajeImpuesto / 100, 2) AS DECIMAL(12,2))) PERSISTED,
    IdReservaHabitacion INT NULL CONSTRAINT FK_FD_RH     REFERENCES res.ReservaHabitacion(IdReservaHabitacion),
    IdPedido            INT NULL CONSTRAINT FK_FD_Pedido REFERENCES coc.Pedido(IdPedido),
    CONSTRAINT UQ_FD_Linea      UNIQUE (IdFactura, NumeroLinea),
    CONSTRAINT CK_FD_Tipo       CHECK (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA','SERVICIO_HABITACION','CARGO_SERVICIO','PENALIZACION')),
    CONSTRAINT CK_FD_Descuento  CHECK (MontoDescuento >= 0 AND MontoDescuento <= CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))
                                       AND PorcentajeDescuento BETWEEN 0 AND 100
                                       AND (MontoDescuento = 0 OR NaturalezaDescuento IS NOT NULL)),
    CONSTRAINT CK_FD_Impuesto   CHECK (PorcentajeImpuesto BETWEEN 0 AND 100),
    CONSTRAINT CK_FD_Cabys      CHECK (CodigoCabys IS NULL OR CodigoCabys NOT LIKE '%[^0-9]%')
);

ALTER TABLE res.Pago ADD CONSTRAINT FK_Pago_Factura FOREIGN KEY (IdFactura) REFERENCES fac.Factura(IdFactura);
GO
-- Líneas de un comprobante: la usan los procedimientos que emiten facturas y notas de crédito
CREATE TYPE fac.tp_LineaFactura AS TABLE(
    Orden               INT IDENTITY(1,1) PRIMARY KEY,
    TipoLinea           VARCHAR(20)   NOT NULL,
    CodigoCabys         CHAR(13)      NULL,
    Descripcion         VARCHAR(200)  NOT NULL,
    Cantidad            DECIMAL(10,2) NOT NULL,
    UnidadMedida        VARCHAR(10)   NOT NULL DEFAULT 'Unid',
    PrecioUnitario      DECIMAL(12,2) NOT NULL,
    IdDescuento         INT           NULL,
    PorcentajeDescuento DECIMAL(5,2)  NOT NULL DEFAULT 0,
    MontoDescuento      DECIMAL(12,2) NOT NULL DEFAULT 0,
    NaturalezaDescuento VARCHAR(80)   NULL,
    PorcentajeImpuesto  DECIMAL(5,2)  NOT NULL DEFAULT 0,
    IdReservaHabitacion INT           NULL,
    IdPedido            INT           NULL
);
GO


  -- 8. EMPLEADOS Y PLANILLA

CREATE TABLE rh.Puesto(
    IdPuesto INT IDENTITY(1,1) CONSTRAINT PK_Puesto PRIMARY KEY,
    Nombre   VARCHAR(60) NOT NULL CONSTRAINT UQ_Puesto UNIQUE,
    IdRol    INT NULL CONSTRAINT FK_Puesto_Rol REFERENCES seg.Rol(IdRol),   -- rol sugerido en la web
    Activo   BIT NOT NULL DEFAULT 1
);

-- Subtipo de Persona: solo guarda lo propio del empleado
CREATE TABLE rh.Empleado(
    IdEmpleado     INT NOT NULL CONSTRAINT PK_Empleado PRIMARY KEY
                       CONSTRAINT FK_Empleado_Persona REFERENCES dbo.Persona(IdPersona),
    IdPuesto       INT NOT NULL CONSTRAINT FK_Empleado_Puesto REFERENCES rh.Puesto(IdPuesto),
    TipoSalario    VARCHAR(10) NOT NULL CONSTRAINT CK_Empleado_TipoSal CHECK (TipoSalario IN ('MENSUAL','POR_HORA')),
    MontoSalario   DECIMAL(12,2) NOT NULL CONSTRAINT CK_Empleado_Salario CHECK (MontoSalario > 0), -- mensual o tarifa/hora
    CuentaIBAN     VARCHAR(22) NULL,
    FechaIngreso   DATE NOT NULL,
    FechaSalida    DATE NULL,
    Activo         BIT NOT NULL DEFAULT 1,
    CONSTRAINT CK_Empleado_Fechas CHECK (FechaSalida IS NULL OR FechaSalida >= FechaIngreso),
    CONSTRAINT CK_Empleado_Baja   CHECK (Activo = 1 OR FechaSalida IS NOT NULL),
    CONSTRAINT CK_Empleado_IBAN   CHECK (CuentaIBAN IS NULL OR (LEN(CuentaIBAN) = 22 AND LEFT(CuentaIBAN, 2) = 'CR'
                                         AND SUBSTRING(CuentaIBAN, 3, 20) NOT LIKE '%[^0-9]%'))
);

CREATE TABLE rh.RegistroHoras(
    IdRegistro      INT IDENTITY(1,1) CONSTRAINT PK_RegistroHoras PRIMARY KEY,
    IdEmpleado      INT NOT NULL CONSTRAINT FK_Horas_Empleado REFERENCES rh.Empleado(IdEmpleado),
    Fecha           DATE NOT NULL,
    HorasOrdinarias DECIMAL(4,2) NOT NULL DEFAULT 0,
    HorasExtra      DECIMAL(4,2) NOT NULL DEFAULT 0,
    Aprobado        BIT NOT NULL DEFAULT 0,
    AprobadoPor     INT NULL CONSTRAINT FK_Horas_Usuario REFERENCES seg.Usuario(IdUsuario),
    CONSTRAINT UQ_RegistroHoras UNIQUE (IdEmpleado, Fecha),
    CONSTRAINT CK_Horas CHECK (HorasOrdinarias BETWEEN 0 AND 12 AND HorasExtra BETWEEN 0 AND 4 AND HorasOrdinarias + HorasExtra <= 12)
);

CREATE TABLE rh.Planilla(
    IdPlanilla      INT IDENTITY(1,1) CONSTRAINT PK_Planilla PRIMARY KEY,
    TipoPeriodo     VARCHAR(10) NOT NULL CONSTRAINT CK_Planilla_Tipo CHECK (TipoPeriodo IN ('QUINCENAL','MENSUAL')),
    FechaInicio     DATE NOT NULL,
    FechaFin        DATE NOT NULL,
    FechaPago       DATE NOT NULL,
    Estado          VARCHAR(10) NOT NULL DEFAULT 'BORRADOR',
    CreadaPor       INT NOT NULL CONSTRAINT FK_Planilla_Creador  REFERENCES seg.Usuario(IdUsuario),
    AprobadaPor     INT NULL     CONSTRAINT FK_Planilla_Aprobador REFERENCES seg.Usuario(IdUsuario),
    FechaAprobacion DATETIME2(0) NULL,
    FechaCreacion   DATETIME2(0) NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT CK_Planilla_Estado    CHECK (Estado IN ('BORRADOR','APROBADA','PAGADA','ANULADA')),
    CONSTRAINT CK_Planilla_Fechas    CHECK (FechaFin >= FechaInicio AND FechaPago >= FechaFin),
    CONSTRAINT CK_Planilla_Separacion CHECK (AprobadaPor IS NULL OR AprobadaPor <> CreadaPor),   -- quien crea no aprueba
    CONSTRAINT CK_Planilla_Aprobada  CHECK (Estado NOT IN ('APROBADA','PAGADA') OR AprobadaPor IS NOT NULL)
);
CREATE UNIQUE INDEX UX_Planilla_Periodo ON rh.Planilla(TipoPeriodo, FechaInicio) WHERE Estado <> 'ANULADA';

CREATE TABLE rh.PlanillaDetalle(
    IdPlanillaDetalle INT IDENTITY(1,1) CONSTRAINT PK_PlanillaDetalle PRIMARY KEY,
    IdPlanilla        INT NOT NULL CONSTRAINT FK_PD_Planilla REFERENCES rh.Planilla(IdPlanilla),
    IdEmpleado        INT NOT NULL CONSTRAINT FK_PD_Empleado REFERENCES rh.Empleado(IdEmpleado),
    SalarioBase       DECIMAL(12,2) NOT NULL,
    HorasOrdinarias   DECIMAL(6,2)  NOT NULL DEFAULT 0,
    HorasExtra        DECIMAL(6,2)  NOT NULL DEFAULT 0,
    MontoHorasExtra   DECIMAL(12,2) NOT NULL DEFAULT 0,
    Bonificaciones    DECIMAL(12,2) NOT NULL DEFAULT 0,
    PorcentajeCCSS    DECIMAL(5,2)  NOT NULL,
    ImpuestoRenta     DECIMAL(12,2) NOT NULL DEFAULT 0,
    OtrasDeducciones  DECIMAL(12,2) NOT NULL DEFAULT 0,
    SalarioBruto  AS (SalarioBase + MontoHorasExtra + Bonificaciones) PERSISTED,
    DeduccionCCSS AS (CAST(ROUND((SalarioBase + MontoHorasExtra + Bonificaciones) * PorcentajeCCSS / 100, 2) AS DECIMAL(12,2))) PERSISTED,
    SalarioNeto   AS (CAST(SalarioBase + MontoHorasExtra + Bonificaciones
                      - ROUND((SalarioBase + MontoHorasExtra + Bonificaciones) * PorcentajeCCSS / 100, 2)
                      - ImpuestoRenta - OtrasDeducciones AS DECIMAL(12,2))) PERSISTED,
    CONSTRAINT UQ_PlanillaDetalle UNIQUE (IdPlanilla, IdEmpleado),
    CONSTRAINT CK_PD_Montos CHECK (SalarioBase >= 0 AND MontoHorasExtra >= 0 AND Bonificaciones >= 0
                                   AND ImpuestoRenta >= 0 AND OtrasDeducciones >= 0 AND PorcentajeCCSS BETWEEN 0 AND 100),
    CONSTRAINT CK_PD_Neto CHECK (SalarioBase + MontoHorasExtra + Bonificaciones - ImpuestoRenta - OtrasDeducciones
                                 - (SalarioBase + MontoHorasExtra + Bonificaciones) * PorcentajeCCSS / 100 >= 0)
);
GO

-- 9. ÍNDICES

CREATE INDEX IX_RH_Habitacion_Fechas ON res.ReservaHabitacion(IdHabitacion, FechaDesde, FechaHasta) INCLUDE (Estado, IdReserva);
CREATE INDEX IX_RH_Reserva          ON res.ReservaHabitacion(IdReserva) INCLUDE (Estado);
CREATE INDEX IX_Reserva_Cliente     ON res.Reserva(IdCliente, Estado);
CREATE INDEX IX_Reserva_Estado      ON res.Reserva(Estado, FechaExpiracion, FechaEntrada);
CREATE INDEX IX_Reserva_Descuento   ON res.Reserva(IdDescuento, Estado) WHERE IdDescuento IS NOT NULL;
CREATE INDEX IX_Pago_Reserva        ON res.Pago(IdReserva) INCLUDE (TipoMovimiento, Monto, Anulado);
CREATE INDEX IX_Abono_Vencimiento   ON res.Abono(Estado, FechaLimite);
CREATE INDEX IX_Temporada_Fechas    ON hab.Temporada(FechaInicio, FechaFin) INCLUDE (PorcentajeAjuste) WHERE Activa = 1;
CREATE INDEX IX_Pedido_Estado       ON coc.Pedido(Estado, FechaPedido);
CREATE INDEX IX_Pedido_RH           ON coc.Pedido(IdReservaHabitacion);
CREATE INDEX IX_Tarjeta_RH          ON hab.TarjetaHabitacion(IdReservaHabitacion, Estado);
CREATE INDEX IX_Bloqueo_Hab         ON hab.BloqueoHabitacion(IdHabitacion, FechaDesde, FechaHasta) WHERE Activo = 1;
CREATE INDEX IX_IntentoLogin        ON seg.IntentoLogin(LoginIngresado, Fecha);
CREATE INDEX IX_IntentoLogin_Ip     ON seg.IntentoLogin(IpOrigen, Fecha);
CREATE INDEX IX_RefreshToken_Usr    ON seg.RefreshToken(IdUsuario) WHERE FechaRevocacion IS NULL;
CREATE INDEX IX_ColaCorreo_Pend     ON dbo.ColaCorreo(FechaCreacion) WHERE Estado = 'PENDIENTE';
CREATE INDEX IX_Factura_Hacienda    ON fac.Factura(EstadoHacienda, FechaEmision) WHERE EstadoHacienda IN ('PENDIENTE','ENVIADA');
CREATE INDEX IX_FD_Pedido           ON fac.FacturaDetalle(IdPedido) WHERE IdPedido IS NOT NULL;
CREATE INDEX IX_Bitacora            ON aud.Bitacora(Tabla, IdRegistro);
GO

-- 10. FUNCIONES

CREATE FUNCTION dbo.fn_Param(@Clave VARCHAR(50)) RETURNS DECIMAL(18,4)
AS
BEGIN
    RETURN (SELECT Valor FROM dbo.Parametro WHERE Clave = @Clave);
END
GO
CREATE FUNCTION dbo.fn_TransicionValida(@Entidad VARCHAR(20), @Origen VARCHAR(20), @Destino VARCHAR(20)) RETURNS BIT
AS
BEGIN
    RETURN CASE WHEN EXISTS (SELECT 1 FROM dbo.TransicionEstado
                             WHERE Entidad = @Entidad AND EstadoOrigen = @Origen AND EstadoDestino = @Destino) THEN 1 ELSE 0 END;
END
GO
-- Una fila por noche del rango [@Desde, @Hasta) — máximo 64 noches (una reservación permite 60)
CREATE FUNCTION dbo.fn_Fechas(@Desde DATE, @Hasta DATE) RETURNS TABLE
AS RETURN
SELECT DATEADD(DAY, x.n, @Desde) AS Fecha
FROM (SELECT a.d * 8 + b.d AS n
      FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7)) a(d)
      CROSS JOIN (VALUES (0),(1),(2),(3),(4),(5),(6),(7)) b(d)) x
WHERE x.n < DATEDIFF(DAY, @Desde, @Hasta);
GO
-- Temporada que aplica a una noche (ninguna fila = tarifa base)
CREATE FUNCTION hab.fn_AjusteTemporada(@Fecha DATE) RETURNS TABLE
AS RETURN
SELECT TOP (1) t.IdTemporada, t.Nombre, t.Tipo, t.PorcentajeAjuste
FROM hab.Temporada t
WHERE t.Activa = 1 AND @Fecha BETWEEN t.FechaInicio AND t.FechaFin
ORDER BY t.IdTemporada;
GO
-- Cotización del hospedaje noche por noche con temporada (mismo redondeo que res.sp_GenerarNoches)
CREATE FUNCTION hab.fn_CotizarHospedaje(@IdTipoHabitacion INT, @Desde DATE, @Hasta DATE, @Personas INT) RETURNS DECIMAL(12,2)
AS
BEGIN
    RETURN (SELECT CAST(ISNULL(SUM(ROUND(t.PrecioNoche * (100 + ISNULL(a.PorcentajeAjuste, 0)) / 100, 2)
                                 + ROUND(t.PrecioPersonaExtra * (100 + ISNULL(a.PorcentajeAjuste, 0)) / 100, 2)
                                   * IIF(@Personas > t.CapacidadBase, @Personas - t.CapacidadBase, 0)), 0) AS DECIMAL(12,2))
            FROM hab.TipoHabitacion t
            CROSS APPLY dbo.fn_Fechas(@Desde, @Hasta) f
            OUTER APPLY hab.fn_AjusteTemporada(f.Fecha) a
            WHERE t.IdTipoHabitacion = @IdTipoHabitacion);
END
GO
-- @Accion: V=ver, C=crear, E=editar, A=anular. El usuario es genérico: solo cuentan sus roles
CREATE FUNCTION seg.fn_TienePermiso(@IdUsuario INT, @CodigoModulo VARCHAR(30), @Accion CHAR(1)) RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1
               FROM seg.Usuario u
               JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario
               JOIN seg.Rol r         ON r.IdRol = ur.IdRol AND r.Activo = 1
               JOIN seg.RolModulo rm  ON rm.IdRol = r.IdRol
               JOIN seg.Modulo m      ON m.IdModulo = rm.IdModulo AND m.Activo = 1
               WHERE u.IdUsuario = @IdUsuario AND u.Activo = 1
                 AND m.Codigo = @CodigoModulo
                 AND (   (@Accion = 'V' AND rm.PuedeVer = 1)    OR (@Accion = 'C' AND rm.PuedeCrear = 1)
                      OR (@Accion = 'E' AND rm.PuedeEditar = 1) OR (@Accion = 'A' AND rm.PuedeAnular = 1)))
        RETURN 1;
    RETURN 0;
END
GO
CREATE FUNCTION res.fn_HabitacionDisponible(@IdHabitacion INT, @Desde DATE, @Hasta DATE, @ExcluirLinea INT) RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion AND (Activa = 0 OR Estado = 'FUERA_SERVICIO'))
        RETURN 0;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
               JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA'
                 AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN')
                 AND lin.FechaDesde < @Hasta AND @Desde < lin.FechaHasta
                 AND (@ExcluirLinea IS NULL OR lin.IdReservaHabitacion <> @ExcluirLinea))
        RETURN 0;
    IF EXISTS (SELECT 1 FROM hab.BloqueoHabitacion b
               WHERE b.IdHabitacion = @IdHabitacion AND b.Activo = 1 AND b.FechaDesde < @Hasta AND @Desde < b.FechaHasta)
        RETURN 0;
    RETURN 1;
END
GO
-- ¿El descuento puede aplicarse a esta reservación? (vigencia, temporada, noches mínimas, cliente frecuente, usos)
CREATE FUNCTION res.fn_DescuentoAplicable(@IdDescuento INT, @IdCliente INT, @Entrada DATE, @Salida DATE, @ExcluirReserva INT) RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1 FROM res.Descuento d
               WHERE d.IdDescuento = @IdDescuento AND d.Activo = 1
                 AND (d.FechaInicio IS NULL OR @Entrada >= d.FechaInicio)
                 AND (d.FechaFin    IS NULL OR @Entrada <= d.FechaFin)
                 AND (d.IdTemporada IS NULL OR EXISTS (SELECT 1 FROM hab.Temporada t
                                                       WHERE t.IdTemporada = d.IdTemporada AND t.Activa = 1
                                                         AND @Entrada BETWEEN t.FechaInicio AND t.FechaFin))
                 AND (d.MinNoches IS NULL OR DATEDIFF(DAY, @Entrada, @Salida) >= d.MinNoches)
                 AND (d.Clase <> 'CLIENTE_FRECUENTE' OR EXISTS (SELECT 1 FROM res.Cliente c WHERE c.IdCliente = @IdCliente AND c.EsFrecuente = 1))
                 AND (d.UsosMaximos IS NULL OR d.UsosMaximos > (SELECT COUNT(*) FROM res.Reserva r
                                                                WHERE r.IdDescuento = d.IdDescuento AND r.Estado NOT IN ('CANCELADA','EXPIRADA')
                                                                  AND (@ExcluirReserva IS NULL OR r.IdReserva <> @ExcluirReserva))))
        RETURN 1;
    RETURN 0;
END
GO
-- Monto que el descuento rebaja del HOSPEDAJE (0 si solo aplica al servicio a la habitación)
CREATE FUNCTION res.fn_MontoDescuento(@IdDescuento INT, @Base DECIMAL(12,2)) RETURNS DECIMAL(12,2)
AS
BEGIN
    DECLARE @m DECIMAL(12,2);
    SELECT @m = CASE WHEN d.Tipo = 'PORCENTAJE' THEN ROUND(@Base * d.Valor / 100, 2)
                     WHEN d.Valor > @Base       THEN @Base
                     ELSE d.Valor END
    FROM res.Descuento d WHERE d.IdDescuento = @IdDescuento AND d.AplicaA IN ('HOSPEDAJE','TODO');
    RETURN ISNULL(@m, 0);
END
GO
-- Reparte lo pagado de la reservación entre sus cuotas, en orden (FIFO)
CREATE FUNCTION res.fn_DistribucionAbonos(@IdReserva INT) RETURNS TABLE
AS RETURN
SELECT a.IdAbono,
       CAST(CASE WHEN r.MontoPagado >= x.Acumulado                       THEN a.MontoProgramado
                 WHEN r.MontoPagado >  x.Acumulado - a.MontoProgramado   THEN r.MontoPagado - (x.Acumulado - a.MontoProgramado)
                 ELSE 0 END AS DECIMAL(12,2)) AS Pagado
FROM res.Abono a
JOIN res.Reserva r ON r.IdReserva = a.IdReserva
CROSS APPLY (SELECT SUM(b.MontoProgramado) AS Acumulado FROM res.Abono b
             WHERE b.IdReserva = a.IdReserva AND b.Numero <= a.Numero AND b.Estado <> 'ANULADO') x
WHERE a.IdReserva = @IdReserva AND a.Estado <> 'ANULADO';
GO
/* Cálculo de cancelación:
   - Horas de antelación = horas entre la cancelación y la hora de check-in del día de entrada
   - Tramo de política según esas horas -> % de lo PAGADO que se retiene
   - Cliente frecuente: rebaja PCT_DESC_PENALIZACION_FRECUENTE sobre ese %                      */
CREATE FUNCTION res.fn_CalculoCancelacion(@IdReserva INT, @Fecha DATETIME2(0))
RETURNS TABLE
AS RETURN
WITH b AS (
    SELECT r.IdReserva, r.MontoPagado, c.EsFrecuente,
           DATEDIFF(HOUR, @Fecha, DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT), CAST(r.FechaEntrada AS DATETIME2(0)))) AS HorasAntelacion
    FROM res.Reserva r JOIN res.Cliente c ON c.IdCliente = r.IdCliente
    WHERE r.IdReserva = @IdReserva
), p AS (
    SELECT b.*, pol.IdPolitica, pol.Nombre AS Politica, ISNULL(pol.PorcentajePenalizacion, 0) AS PorcentajePenalizacion
    FROM b
    OUTER APPLY (SELECT TOP (1) x.IdPolitica, x.Nombre, x.PorcentajePenalizacion
                 FROM res.PoliticaCancelacion x
                 WHERE x.Activa = 1 AND x.HorasMinimas <= IIF(b.HorasAntelacion < 0, 0, b.HorasAntelacion)
                 ORDER BY x.HorasMinimas DESC) pol
), k AS (
    SELECT p.*, CAST(IIF(p.EsFrecuente = 1,
                     p.PorcentajePenalizacion * (100 - dbo.fn_Param('PCT_DESC_PENALIZACION_FRECUENTE')) / 100,
                     p.PorcentajePenalizacion) AS DECIMAL(5,2)) AS PorcentajeAplicado
    FROM p
)
SELECT IdReserva, HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado, MontoPagado,
       CAST(ROUND(MontoPagado * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2))               AS MontoRetenido,
       CAST(MontoPagado - ROUND(MontoPagado * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2)) AS MontoReembolso
FROM k;
GO

/* 11. VISTAS */
-- Seguimiento del pedido para la app: etapa, minutos restantes y hora estimada
CREATE VIEW coc.vw_SeguimientoPedido
AS
SELECT p.IdPedido, p.IdReservaHabitacion, r.IdCliente, h.Codigo AS Habitacion, p.Estado,
       CASE p.Estado WHEN 'PENDIENTE' THEN 0 WHEN 'CONFIRMADO' THEN 1 WHEN 'EN_PREPARACION' THEN 2
                     WHEN 'EMPAQUETADO' THEN 3 WHEN 'EN_CAMINO' THEN 4 WHEN 'ENTREGADO' THEN 5 ELSE -1 END AS Etapa,
       p.FechaPedido, p.Subtotal, p.CargoServicio, p.Impuesto, p.Total,
       p.MinPreparacionEst, p.MinEmpaqueEst, p.MinEntregaEst,
       x.MinutosRestantes,
       CASE WHEN p.Estado = 'ENTREGADO' THEN p.FechaEntregado
            WHEN p.Estado = 'CANCELADO' THEN NULL
            ELSE DATEADD(MINUTE, x.MinutosRestantes, SYSDATETIME()) END AS HoraEstimadaEntrega,
       CASE WHEN p.Estado = 'ENTREGADO' THEN 100 WHEN p.Estado = 'CANCELADO' THEN 0
            ELSE CAST(100 - 100.0 * x.MinutosRestantes / NULLIF(p.MinPreparacionEst + p.MinEmpaqueEst + p.MinEntregaEst, 0) AS INT) END AS Progreso,
       CAST(CASE WHEN p.Estado IN ('PENDIENTE','CONFIRMADO') THEN 1 ELSE 0 END AS BIT) AS PuedeCancelarse
FROM coc.Pedido p
JOIN hab.Habitacion h         ON h.IdHabitacion = p.IdHabitacion
JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
JOIN res.Reserva r            ON r.IdReserva = lin.IdReserva
CROSS APPLY (SELECT DATEDIFF(MINUTE, p.FechaPreparacion, SYSDATETIME()) AS TPrep,
                    DATEDIFF(MINUTE, p.FechaEmpaquetado, SYSDATETIME()) AS TEmp,
                    DATEDIFF(MINUTE, p.FechaEnCamino,    SYSDATETIME()) AS TEnt) t
CROSS APPLY (SELECT CASE p.Estado
        WHEN 'PENDIENTE'      THEN p.MinPreparacionEst + p.MinEmpaqueEst + p.MinEntregaEst
        WHEN 'CONFIRMADO'     THEN p.MinPreparacionEst + p.MinEmpaqueEst + p.MinEntregaEst
        WHEN 'EN_PREPARACION' THEN IIF(p.MinPreparacionEst > t.TPrep, p.MinPreparacionEst - t.TPrep, 0) + p.MinEmpaqueEst + p.MinEntregaEst
        WHEN 'EMPAQUETADO'    THEN IIF(p.MinEmpaqueEst > t.TEmp, p.MinEmpaqueEst - t.TEmp, 0) + p.MinEntregaEst
        WHEN 'EN_CAMINO'      THEN IIF(p.MinEntregaEst > t.TEnt, p.MinEntregaEst - t.TEnt, 0)
        ELSE 0 END AS MinutosRestantes) x;
GO
CREATE VIEW hab.vw_OcupacionHoy
AS
SELECT e.Codigo AS Edificio, COUNT(*) AS TotalHabitaciones,
       SUM(CASE WHEN h.Estado = 'OCUPADA'  THEN 1 ELSE 0 END) AS Ocupadas,
       SUM(CASE WHEN h.Estado = 'LIMPIEZA' THEN 1 ELSE 0 END) AS EnLimpieza,
       SUM(CASE WHEN h.Estado IN ('MANTENIMIENTO','FUERA_SERVICIO') THEN 1 ELSE 0 END) AS FueraDeServicio,
       SUM(a.Reservada) AS ReservadasHoy,
       CAST(100.0 * SUM(a.Reservada) / COUNT(*) AS DECIMAL(5,2)) AS PorcentajeOcupacion
FROM hab.Habitacion h
JOIN hab.Piso p     ON p.IdPiso = h.IdPiso
JOIN hab.Edificio e ON e.IdEdificio = p.IdEdificio
OUTER APPLY (SELECT CASE WHEN EXISTS (
                 SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                 WHERE lin.IdHabitacion = h.IdHabitacion AND lin.Estado = 'ACTIVA'
                   AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN')
                   AND lin.FechaDesde <= CAST(SYSDATETIME() AS DATE) AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
             THEN 1 ELSE 0 END AS Reservada) a
WHERE h.Activa = 1
GROUP BY e.Codigo;
GO
-- Amenidades de cada habitación: las de su tipo + los extras propios de la habitación
CREATE VIEW hab.vw_AmenidadesHabitacion
AS
SELECT h.IdHabitacion, h.Codigo AS Habitacion, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(0 AS BIT) AS EsExtra
FROM hab.Habitacion h
JOIN hab.TipoHabitacionAmenidad ta ON ta.IdTipoHabitacion = h.IdTipoHabitacion
JOIN hab.Amenidad a ON a.IdAmenidad = ta.IdAmenidad AND a.Activa = 1
UNION ALL
SELECT h.IdHabitacion, h.Codigo, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(1 AS BIT)
FROM hab.HabitacionAmenidad ha
JOIN hab.Habitacion h ON h.IdHabitacion = ha.IdHabitacion
JOIN hab.Amenidad a   ON a.IdAmenidad = ha.IdAmenidad AND a.Activa = 1
WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad ta
                  WHERE ta.IdTipoHabitacion = h.IdTipoHabitacion AND ta.IdAmenidad = ha.IdAmenidad);
GO

-- 12. DISPARADORES
---------- Seguridad ----------
CREATE TRIGGER seg.trg_Usuario_Seguridad ON seg.Usuario AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF UPDATE(IdUsuario) THROW 50106, N'Un usuario no puede pasar a otra persona.', 1;
        -- Cambio de contraseña o desactivación: se invalidan JWT (SecurityStamp) y refresh tokens
        DECLARE @Af TABLE (IdUsuario INT PRIMARY KEY);
        INSERT @Af SELECT i.IdUsuario FROM inserted i JOIN deleted d ON d.IdUsuario = i.IdUsuario
        WHERE i.PasswordHash <> d.PasswordHash OR (d.Activo = 1 AND i.Activo = 0);
        UPDATE u SET SecurityStamp = NEWID() FROM seg.Usuario u JOIN @Af a ON a.IdUsuario = u.IdUsuario;
        UPDATE t SET FechaRevocacion = SYSDATETIME() FROM seg.RefreshToken t JOIN @Af a ON a.IdUsuario = t.IdUsuario
        WHERE t.FechaRevocacion IS NULL;
    END
    -- Bitácora: el hash JAMÁS se registra
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'seg.Usuario', IIF(d.IdUsuario IS NULL, 'INSERT', 'UPDATE'), i.IdUsuario,
           CASE WHEN d.IdUsuario IS NOT NULL THEN (SELECT d.NombreUsuario, d.Activo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.NombreUsuario, i.Activo, IIF(d.PasswordHash <> i.PasswordHash, 1, 0) AS PasswordCambiada
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdUsuario = i.IdUsuario
    WHERE d.IdUsuario IS NULL OR i.PasswordHash <> d.PasswordHash OR i.Activo <> d.Activo OR i.NombreUsuario <> d.NombreUsuario;
END
GO
-- Roles sobre el usuario genérico: los de SISTEMA exigen un empleado activo; los de APP, un cliente activo
CREATE TRIGGER seg.trg_UsuarioRol_Validar ON seg.UsuarioRol AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted) AND (UPDATE(IdUsuario) OR UPDATE(IdRol))
        THROW 50107, N'Una asignación de rol no se modifica: se quita y se asigna otra.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN seg.Rol r ON r.IdRol = i.IdRol
               WHERE (r.Ambito = 'SISTEMA' AND NOT EXISTS (SELECT 1 FROM rh.Empleado e  WHERE e.IdEmpleado = i.IdUsuario AND e.Activo = 1))
                  OR (r.Ambito = 'APP'     AND NOT EXISTS (SELECT 1 FROM res.Cliente c  WHERE c.IdCliente  = i.IdUsuario AND c.Activo = 1)))
        THROW 50102, N'Los roles del sistema requieren un empleado activo y los roles de la app un cliente activo.', 1;
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'seg.UsuarioRol', IIF(i.IdUsuarioRol IS NULL, 'DELETE', IIF(d.IdUsuarioRol IS NULL, 'INSERT', 'UPDATE')),
           COALESCE(i.IdUsuario, d.IdUsuario),
           CASE WHEN d.IdUsuarioRol IS NOT NULL THEN CONCAT('{"IdRol":', d.IdRol, '}') END,
           CASE WHEN i.IdUsuarioRol IS NOT NULL THEN CONCAT('{"IdRol":', i.IdRol, '}') END,
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i FULL OUTER JOIN deleted d ON d.IdUsuarioRol = i.IdUsuarioRol;
END
GO
-- ---------- Habitaciones ----------
CREATE TRIGGER hab.trg_Temporada_Validar ON hab.Temporada AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hab.Temporada t ON t.IdTemporada <> i.IdTemporada
               WHERE i.Activa = 1 AND t.Activa = 1 AND t.FechaInicio <= i.FechaFin AND i.FechaInicio <= t.FechaFin)
        THROW 50140, N'La temporada se traslapa con otra temporada activa.', 1;
    -- Las reservas ya hechas no cambian: su precio por noche quedó congelado en res.ReservaHabitacionNoche
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'hab.Temporada', IIF(d.IdTemporada IS NULL, 'INSERT', 'UPDATE'), i.IdTemporada,
           CASE WHEN d.IdTemporada IS NOT NULL THEN (SELECT d.Tipo, d.FechaInicio, d.FechaFin, d.PorcentajeAjuste, d.Activa
                                                      FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.Tipo, i.FechaInicio, i.FechaFin, i.PorcentajeAjuste, i.Activa FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdTemporada = i.IdTemporada;
END
GO
CREATE TRIGGER hab.trg_Bloqueo_Validar ON hab.BloqueoHabitacion AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted b
               JOIN res.ReservaHabitacion lin ON lin.IdHabitacion = b.IdHabitacion
               JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE b.Activo = 1 AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN')
                 AND lin.FechaDesde < b.FechaHasta AND b.FechaDesde < lin.FechaHasta)
        THROW 50012, N'No se puede bloquear: hay reservaciones activas en ese rango. Reubíquelas primero.', 1;
END
GO
CREATE TRIGGER hab.trg_Tarjeta_Validar ON hab.TarjetaHabitacion AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(TokenQRHash) OR UPDATE(IdHabitacion) OR UPDATE(CodigoTarjeta))
        THROW 50043, N'Los datos de una tarjeta emitida no se modifican: revóquela y emita otra.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdTarjeta = i.IdTarjeta WHERE d.Estado <> 'ACTIVA' AND i.Estado = 'ACTIVA')
        THROW 50044, N'Una tarjeta revocada o expirada no puede reactivarse.', 1;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = i.IdReservaHabitacion
               JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE i.Estado = 'ACTIVA' AND (lin.IdHabitacion <> i.IdHabitacion OR lin.Estado <> 'ACTIVA' OR r.Estado <> 'CHECKIN'))
        THROW 50045, N'Solo se emiten tarjetas para habitaciones con check-in activo.', 1;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
               WHERE lin.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND (SELECT COUNT(*) FROM hab.TarjetaHabitacion t
                      WHERE t.IdReservaHabitacion = lin.IdReservaHabitacion AND t.Estado = 'ACTIVA') > lin.Adultos + lin.Ninos)
        THROW 50046, N'Ya existe una tarjeta activa por cada huésped de la habitación.', 1;
END
GO
-- ---------- Descuentos ----------
CREATE TRIGGER res.trg_Descuento_Control ON res.Descuento AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdDescuento = i.IdDescuento
               WHERE (i.Tipo <> d.Tipo OR i.Valor <> d.Valor OR i.AplicaA <> d.AplicaA OR i.Clase <> d.Clase
                      OR ISNULL(i.Codigo, '') <> ISNULL(d.Codigo, ''))
                 AND EXISTS (SELECT 1 FROM res.Reserva r WHERE r.IdDescuento = i.IdDescuento))
        THROW 50150, N'El descuento ya fue usado: sus condiciones no cambian. Desactívelo y cree otro.', 1;
END
GO
-- ---------- Reservas ----------
CREATE TRIGGER res.trg_Reserva_Validar ON res.Reserva AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE Estado <> 'PENDIENTE')
            THROW 50033, N'Toda reservación nueva inicia en estado PENDIENTE.', 1;
        IF EXISTS (SELECT 1 FROM inserted WHERE FechaEntrada < CAST(SYSDATETIME() AS DATE))
            THROW 50001, N'No se puede reservar en fechas pasadas.', 1;
    END
    ELSE
    BEGIN
        IF UPDATE(IdCliente) THROW 50034, N'No se puede cambiar el cliente de una reservación.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdReserva = i.IdReserva
                   WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('RESERVA', d.Estado, i.Estado) = 0)
            THROW 50035, N'Cambio de estado de reservación no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdReserva = i.IdReserva
                   WHERE d.Estado IN ('CHECKOUT','CANCELADA','EXPIRADA','NO_SHOW')
                     AND (i.Total <> d.Total OR i.FechaEntrada <> d.FechaEntrada OR i.FechaSalida <> d.FechaSalida
                          OR ISNULL(i.IdDescuento, 0) <> ISNULL(d.IdDescuento, 0)))
            THROW 50036, N'La reservación está cerrada: sus montos, fechas y descuento ya no se modifican.', 1;
    END
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'res.Reserva', IIF(d.IdReserva IS NULL, 'INSERT', 'UPDATE'), i.IdReserva,
           CASE WHEN d.IdReserva IS NOT NULL THEN (SELECT d.Estado, d.FechaEntrada, d.FechaSalida, d.IdDescuento, d.Total,
                                                          d.AnticipoRequerido, d.MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.Estado, i.FechaEntrada, i.FechaSalida, i.IdDescuento, i.Total, i.AnticipoRequerido, i.MontoPagado
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdReserva = i.IdReserva;
END
GO
-- Corazón anti doble-reserva: capacidad, rango, fuera de servicio, traslape y bloqueos
CREATE TRIGGER res.trg_ReservaHabitacion_Validar ON res.ReservaHabitacion AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(IdReserva) OR UPDATE(IdHabitacion) OR UPDATE(PrecioNoche)
                                           OR UPDATE(PrecioPersonaExtra) OR UPDATE(CapacidadBase))
        THROW 50013, N'No se modifica la habitación ni el precio pactado de una línea: use el cambio de habitación.', 1;
    -- Solo se recalculó el monto: no hace falta revalidar disponibilidad
    IF EXISTS (SELECT 1 FROM deleted) AND NOT (UPDATE(FechaDesde) OR UPDATE(FechaHasta) OR UPDATE(Estado)
                                               OR UPDATE(Adultos) OR UPDATE(Ninos))
        RETURN;
    IF NOT EXISTS (SELECT 1 FROM inserted WHERE Estado = 'ACTIVA') RETURN;

    IF EXISTS (SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.Estado = 'ACTIVA' AND (i.FechaDesde < r.FechaEntrada OR i.FechaHasta > r.FechaSalida
                                              OR r.Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN')))
        THROW 50014, N'Las fechas deben estar dentro de la reservación y ésta debe estar activa.', 1;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN hab.Habitacion h ON h.IdHabitacion = i.IdHabitacion
               JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
               WHERE i.Estado = 'ACTIVA' AND i.Adultos + i.Ninos > t.CapacidadMaxima)
        THROW 50015, N'La cantidad de personas supera la capacidad máxima de la habitación.', 1;

    IF EXISTS (SELECT 1 FROM inserted i JOIN hab.Habitacion h ON h.IdHabitacion = i.IdHabitacion
               WHERE i.Estado = 'ACTIVA' AND (h.Activa = 0 OR h.Estado = 'FUERA_SERVICIO'))
        THROW 50016, N'La habitación está fuera de servicio.', 1;

    IF EXISTS (SELECT 1 FROM inserted i
               JOIN res.ReservaHabitacion o WITH (UPDLOCK, HOLDLOCK)
                    ON o.IdHabitacion = i.IdHabitacion AND o.IdReservaHabitacion <> i.IdReservaHabitacion
               JOIN res.Reserva r ON r.IdReserva = o.IdReserva
               WHERE i.Estado = 'ACTIVA' AND o.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN')
                 AND o.FechaDesde < i.FechaHasta AND i.FechaDesde < o.FechaHasta)
        THROW 50017, N'La habitación ya está reservada en ese rango de fechas.', 1;

    IF EXISTS (SELECT 1 FROM inserted i JOIN hab.BloqueoHabitacion b ON b.IdHabitacion = i.IdHabitacion
               WHERE i.Estado = 'ACTIVA' AND b.Activo = 1 AND b.FechaDesde < i.FechaHasta AND i.FechaDesde < b.FechaHasta)
        THROW 50018, N'La habitación está bloqueada por mantenimiento en esas fechas.', 1;
END
GO
CREATE TRIGGER res.trg_Huesped_Capacidad ON res.Huesped AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
               WHERE lin.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND (SELECT COUNT(*) FROM res.Huesped h WHERE h.IdReservaHabitacion = lin.IdReservaHabitacion) > lin.Adultos + lin.Ninos)
        THROW 50019, N'Hay más huéspedes registrados que personas en la reservación. Actualice la ocupación primero.', 1;
END
GO
CREATE TRIGGER res.trg_Pago_Procesar ON res.Pago AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(Monto) OR UPDATE(IdReserva) OR UPDATE(TipoMovimiento) OR UPDATE(Metodo))
        THROW 50090, N'Un pago no se modifica: se anula y se registra uno nuevo.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPago = i.IdPago WHERE d.Anulado = 1 AND i.Anulado = 0)
        THROW 50091, N'Un pago anulado no puede reactivarse.', 1;
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento <> 'REEMBOLSO' AND r.Estado IN ('CANCELADA','EXPIRADA','NO_SHOW'))
        THROW 50092, N'No se reciben pagos en una reservación cancelada, expirada o no presentada.', 1;

    DECLARE @Res TABLE (IdReserva INT PRIMARY KEY);
    INSERT @Res SELECT DISTINCT IdReserva FROM inserted;

    IF EXISTS (SELECT 1 FROM @Res x
               CROSS APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                            FROM res.Pago p WHERE p.IdReserva = x.IdReserva AND p.Anulado = 0) s
               WHERE s.Neto < 0)
        THROW 50093, N'El reembolso supera el monto pagado.', 1;

    UPDATE r SET MontoPagado = ISNULL(s.Neto, 0)
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    OUTER APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                 FROM res.Pago p WHERE p.IdReserva = r.IdReserva AND p.Anulado = 0) s;

    -- Abono mínimo (PCT_ABONO_MINIMO del total), salvo que el pago cancele el saldo
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento = 'ABONO' AND r.MontoPagado < r.Total
                 AND i.Monto < ROUND(r.Total * dbo.fn_Param('PCT_ABONO_MINIMO') / 100, 2))
        THROW 50160, N'El abono es menor al mínimo permitido (parámetro PCT_ABONO_MINIMO) y no cancela el saldo.', 1;

    -- Lo pagado se aplica a las cuotas del plan de abonos en orden
    UPDATE a SET MontoPagado = d.Pagado,
                 Estado    = CASE WHEN d.Pagado >= a.MontoProgramado THEN 'PAGADO'
                                  WHEN a.FechaLimite < SYSDATETIME() THEN 'VENCIDO' ELSE 'PENDIENTE' END,
                 FechaPago = CASE WHEN d.Pagado >= a.MontoProgramado THEN ISNULL(a.FechaPago, SYSDATETIME()) END
    FROM @Res x
    JOIN res.Reserva r ON r.IdReserva = x.IdReserva AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT')
    CROSS APPLY res.fn_DistribucionAbonos(x.IdReserva) d
    JOIN res.Abono a ON a.IdAbono = d.IdAbono;

    -- Anticipo cubierto -> CONFIRMADA (la habitación deja de expirar)
    DECLARE @Conf TABLE (IdReserva INT);
    UPDATE r SET Estado = 'CONFIRMADA', FechaExpiracion = NULL, FechaModificacion = SYSDATETIME()
    OUTPUT inserted.IdReserva INTO @Conf
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE r.Estado = 'PENDIENTE' AND r.MontoPagado >= r.AnticipoRequerido;

    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' confirmada'),
           CONCAT(N'Recibimos su anticipo. Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ',
                  CONVERT(CHAR(10), r.FechaSalida, 103), N' está confirmada. Saldo pendiente: ', FORMAT(r.SaldoTotal, 'N2'), N'.'),
           'RESERVA_CONFIRMADA', r.IdReserva
    FROM @Conf k JOIN res.Reserva r ON r.IdReserva = k.IdReserva JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente;

    -- Comprobante cubierto -> PAGADA (las notas de crédito no se pagan)
    UPDATE f SET Estado = 'PAGADA'
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE f.Estado = 'EMITIDA' AND f.TipoDocumento <> 'NC' AND r.MontoPagado >= f.Total;

    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'res.Pago', IIF(d.IdPago IS NULL, 'INSERT', 'UPDATE'), i.IdPago,
           CASE WHEN d.IdPago IS NOT NULL THEN (SELECT d.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.IdReserva, i.TipoMovimiento, i.Metodo, i.Monto, i.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdPago = i.IdPago;
END
GO
-- ---------- Cocina ----------
CREATE TRIGGER coc.trg_Pedido_Validar ON coc.Pedido AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    DECLARE @IdUsuario INT = TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT);
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE Estado <> 'PENDIENTE')
            THROW 50074, N'Todo pedido nuevo inicia en estado PENDIENTE.', 1;
        IF EXISTS (SELECT 1 FROM inserted i
                   JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = i.IdReservaHabitacion
                   JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE lin.Estado <> 'ACTIVA' OR r.Estado <> 'CHECKIN' OR lin.IdHabitacion <> i.IdHabitacion)
            THROW 50072, N'Solo se puede pedir servicio a la habitación durante una estadía activa.', 1;
        INSERT coc.PedidoHistorial(IdPedido, EstadoAnterior, EstadoNuevo, IdUsuario)
        SELECT IdPedido, NULL, Estado, @IdUsuario FROM inserted;
        RETURN;
    END
    IF UPDATE(IdReservaHabitacion) OR UPDATE(IdHabitacion)
        THROW 50075, N'No se puede cambiar la habitación de un pedido.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPedido = i.IdPedido
               WHERE d.Estado IN ('EN_PREPARACION','EMPAQUETADO','EN_CAMINO','ENTREGADO') AND i.Estado = 'CANCELADO')
        THROW 50083, N'El pedido ya está en preparación: la cancelación está bloqueada.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPedido = i.IdPedido
               WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('PEDIDO', d.Estado, i.Estado) = 0)
        THROW 50076, N'Cambio de estado no permitido: las etapas del pedido deben seguir su orden.', 1;

    INSERT coc.PedidoHistorial(IdPedido, EstadoAnterior, EstadoNuevo, IdUsuario)
    SELECT i.IdPedido, d.Estado, i.Estado, @IdUsuario
    FROM inserted i JOIN deleted d ON d.IdPedido = i.IdPedido WHERE i.Estado <> d.Estado;

    -- Pedido cancelado: devolver existencias
    UPDATE pm SET Stock = pm.Stock + x.Cant
    FROM coc.ProductoMenu pm
    JOIN (SELECT pd.IdProducto, SUM(pd.Cantidad) AS Cant
          FROM coc.PedidoDetalle pd
          JOIN inserted i ON i.IdPedido = pd.IdPedido
          JOIN deleted d  ON d.IdPedido = i.IdPedido
          WHERE i.Estado = 'CANCELADO' AND d.Estado <> 'CANCELADO'
          GROUP BY pd.IdProducto) x ON x.IdProducto = pm.IdProducto
    WHERE pm.Stock IS NOT NULL;
END
GO
CREATE TRIGGER coc.trg_PedidoDetalle_Validar ON coc.PedidoDetalle AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM coc.Pedido p WHERE p.Estado <> 'PENDIENTE'
               AND p.IdPedido IN (SELECT IdPedido FROM inserted UNION SELECT IdPedido FROM deleted))
        THROW 50077, N'Solo se modifica el detalle de un pedido PENDIENTE.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN coc.ProductoMenu pm ON pm.IdProducto = i.IdProducto WHERE pm.Disponible = 0)
        THROW 50073, N'Uno o más productos no están disponibles.', 1;

    -- Existencias en tiempo real: el CHECK Stock >= 0 impide vender lo que no hay
    UPDATE pm SET Stock = pm.Stock - n.Cant
    FROM coc.ProductoMenu pm
    JOIN (SELECT IdProducto, SUM(Cant) AS Cant
          FROM (SELECT IdProducto, CAST(Cantidad AS INT) AS Cant FROM inserted
                UNION ALL
                SELECT IdProducto, -CAST(Cantidad AS INT) FROM deleted) m
          GROUP BY IdProducto) n ON n.IdProducto = pm.IdProducto
    WHERE pm.Stock IS NOT NULL AND n.Cant <> 0;

    DECLARE @Serv DECIMAL(9,4) = dbo.fn_Param('PCT_SERVICIO'), @IVA DECIMAL(9,4) = dbo.fn_Param('PCT_IVA');
    UPDATE p SET Subtotal      = ISNULL(s.Sub, 0),
                 CargoServicio = ROUND(ISNULL(s.Sub, 0) * @Serv / 100, 2),
                 Impuesto      = ROUND(ISNULL(s.Sub, 0) * @IVA  / 100, 2)
    FROM coc.Pedido p
    OUTER APPLY (SELECT SUM(d.Subtotal) AS Sub FROM coc.PedidoDetalle d WHERE d.IdPedido = p.IdPedido) s
    WHERE p.IdPedido IN (SELECT IdPedido FROM inserted UNION SELECT IdPedido FROM deleted);
END
GO
-- ---------- Facturación electrónica ----------
CREATE TRIGGER fac.trg_Factura_Control ON fac.Factura AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE Estado <> 'EMITIDA' OR EstadoHacienda <> 'PENDIENTE')
            THROW 50063, N'Todo comprobante nuevo se emite en estado EMITIDA y PENDIENTE de envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN fac.Factura o ON o.IdFactura = i.IdFacturaReferencia
                   WHERE i.TipoDocumento = 'NC'
                     AND (o.TipoDocumento = 'NC' OR o.Estado = 'ANULADA' OR o.IdReserva <> i.IdReserva OR o.Total <> i.Total))
            THROW 50170, N'La nota de crédito debe anular por el total un comprobante vigente de la misma reservación.', 1;
    END
    ELSE
    BEGIN
        IF UPDATE(Subtotal) OR UPDATE(Descuento) OR UPDATE(Impuesto) OR UPDATE(Total) OR UPDATE(IdReserva)
           OR UPDATE(IdCliente) OR UPDATE(FechaEmision) OR UPDATE(TipoFactura) OR UPDATE(TipoDocumento)
           OR UPDATE(Consecutivo) OR UPDATE(Clave) OR UPDATE(CodigoActividad) OR UPDATE(IdFacturaReferencia)
           OR UPDATE(ReceptorNombre) OR UPDATE(ReceptorTipoId) OR UPDATE(ReceptorIdentificacion) OR UPDATE(ReceptorCorreo)
           OR UPDATE(CondicionVenta) OR UPDATE(Moneda) OR UPDATE(TipoCambio)
            THROW 50064, N'Un comprobante emitido es inmutable: solo se paga, se anula con nota de crédito o se registra su envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('FACTURA', d.Estado, i.Estado) = 0)
            THROW 50065, N'Cambio de estado de factura no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.EstadoHacienda <> d.EstadoHacienda AND dbo.fn_TransicionValida('HACIENDA', d.EstadoHacienda, i.EstadoHacienda) = 0)
            THROW 50173, N'Cambio de estado ante Hacienda no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE d.EstadoHacienda <> 'PENDIENTE'
                     AND (ISNULL(i.XmlComprobante, 0x) <> ISNULL(d.XmlComprobante, 0x) OR ISNULL(i.MedioPago, '') <> ISNULL(d.MedioPago, '')))
            THROW 50174, N'El XML y el medio de pago de un comprobante ya enviado a Hacienda no se modifican.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA'
                     AND NOT EXISTS (SELECT 1 FROM fac.Factura nc WHERE nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'))
            THROW 50171, N'Un comprobante solo se anula emitiendo su nota de crédito (fac.sp_AnularFactura).', 1;

        -- Anulación: liberar pedidos para refacturar y notificar al cliente por correo
        UPDATE p SET Facturado = 0
        FROM coc.Pedido p
        WHERE p.IdPedido IN (SELECT fd.IdPedido FROM fac.FacturaDetalle fd
                             JOIN inserted i ON i.IdFactura = fd.IdFactura
                             JOIN deleted d  ON d.IdFactura = i.IdFactura
                             WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA');

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT i.ReceptorCorreo, CONCAT(N'Anulación del comprobante ', i.Consecutivo),
               CONCAT(N'Le informamos que el comprobante ', i.Consecutivo, N' por ', FORMAT(i.Total, 'N2'),
                      N' fue anulado el ', FORMAT(i.FechaAnulacion, 'dd/MM/yyyy HH:mm'), N' mediante la nota de crédito ',
                      nc.Consecutivo, N'. Motivo: ', i.MotivoAnulacion),
               'FACTURA_ANULADA', i.IdFactura
        FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
        JOIN fac.Factura nc ON nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'
        WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA';
    END
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'fac.Factura', IIF(d.IdFactura IS NULL, 'INSERT', 'UPDATE'), i.IdFactura,
           CASE WHEN d.IdFactura IS NOT NULL THEN (SELECT d.Estado, d.EstadoHacienda FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.TipoDocumento, i.Consecutivo, i.Estado, i.EstadoHacienda, i.Total, i.MotivoAnulacion
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdFactura = i.IdFactura;
END
GO
CREATE TRIGGER fac.trg_FacturaDetalle_Insertar ON fac.FacturaDetalle AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN fac.Factura f ON f.IdFactura = i.IdFactura WHERE f.Estado <> 'EMITIDA')
        THROW 50066, N'No se agregan líneas a una factura pagada o anulada.', 1;
    -- El encabezado debe cuadrar con la suma de sus líneas
    IF EXISTS (SELECT 1 FROM fac.Factura f
               JOIN (SELECT IdFactura, SUM(MontoTotal) AS Sub, SUM(MontoDescuento) AS Des, SUM(MontoImpuesto) AS Imp
                     FROM fac.FacturaDetalle WHERE IdFactura IN (SELECT IdFactura FROM inserted)
                     GROUP BY IdFactura) x ON x.IdFactura = f.IdFactura
               WHERE f.Subtotal <> x.Sub OR f.Descuento <> x.Des OR f.Impuesto <> x.Imp)
        THROW 50067, N'Los totales del comprobante no coinciden con la suma de sus líneas.', 1;
END
GO
-- ---------- Planilla ----------
-- Baja del empleado: pierde los roles del sistema y sus sesiones. Si no le queda ningún rol (no es cliente), el usuario se desactiva
CREATE TRIGGER rh.trg_Empleado_Validar ON rh.Empleado AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50120, N'Un empleado no puede pasar a otra persona.', 1;
    DECLARE @Baja TABLE (IdUsuario INT PRIMARY KEY);
    INSERT @Baja
    SELECT i.IdEmpleado FROM inserted i LEFT JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
    WHERE i.Activo = 0 AND (d.IdEmpleado IS NULL OR d.Activo = 1)
      AND EXISTS (SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario = i.IdEmpleado);
    IF NOT EXISTS (SELECT 1 FROM @Baja) RETURN;
    DELETE ur FROM seg.UsuarioRol ur
    JOIN seg.Rol r  ON r.IdRol = ur.IdRol
    JOIN @Baja b    ON b.IdUsuario = ur.IdUsuario
    WHERE r.Ambito = 'SISTEMA';
    UPDATE t SET FechaRevocacion = SYSDATETIME()
    FROM seg.RefreshToken t JOIN @Baja b ON b.IdUsuario = t.IdUsuario WHERE t.FechaRevocacion IS NULL;
    UPDATE u SET SecurityStamp = NEWID(),
                 Activo = CASE WHEN EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = u.IdUsuario) THEN u.Activo ELSE 0 END
    FROM seg.Usuario u JOIN @Baja b ON b.IdUsuario = u.IdUsuario;
END
GO
CREATE TRIGGER rh.trg_Planilla_Control ON rh.Planilla AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF UPDATE(FechaInicio) OR UPDATE(FechaFin) OR UPDATE(TipoPeriodo) OR UPDATE(CreadaPor)
        THROW 50122, N'El periodo de una planilla no se modifica: anúlela y genere otra.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPlanilla = i.IdPlanilla
               WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('PLANILLA', d.Estado, i.Estado) = 0)
        THROW 50121, N'Cambio de estado de planilla no permitido.', 1;
END
GO
CREATE TRIGGER rh.trg_PlanillaDetalle_Control ON rh.PlanillaDetalle AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM rh.Planilla p WHERE p.Estado <> 'BORRADOR'
               AND p.IdPlanilla IN (SELECT IdPlanilla FROM inserted UNION SELECT IdPlanilla FROM deleted))
        THROW 50123, N'La planilla ya fue aprobada o pagada: su detalle no se modifica.', 1;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(IdEmpleado) OR UPDATE(IdPlanilla))
        THROW 50124, N'No se cambia el empleado ni la planilla de una línea.', 1;
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'rh.PlanillaDetalle',
           CASE WHEN i.IdPlanillaDetalle IS NULL THEN 'DELETE' WHEN d.IdPlanillaDetalle IS NULL THEN 'INSERT' ELSE 'UPDATE' END,
           COALESCE(i.IdPlanillaDetalle, d.IdPlanillaDetalle),
           CASE WHEN d.IdPlanillaDetalle IS NOT NULL THEN (SELECT d.IdEmpleado, d.SalarioBase, d.MontoHorasExtra, d.Bonificaciones,
                d.ImpuestoRenta, d.OtrasDeducciones, d.SalarioNeto FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           CASE WHEN i.IdPlanillaDetalle IS NOT NULL THEN (SELECT i.IdEmpleado, i.SalarioBase, i.MontoHorasExtra, i.Bonificaciones,
                i.ImpuestoRenta, i.OtrasDeducciones, i.SalarioNeto FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i FULL OUTER JOIN deleted d ON d.IdPlanillaDetalle = i.IdPlanillaDetalle;
END
GO
-- ---------- Inmutabilidad: nada crítico se borra ----------
CREATE TRIGGER res.trg_Reserva_NoBorrar ON res.Reserva INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50900, N'Las reservaciones no se eliminan: se cancelan.', 1;
END
GO
CREATE TRIGGER res.trg_ReservaHab_NoBorrar ON res.ReservaHabitacion INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50901, N'Las líneas de reservación no se eliminan.', 1;
END
GO
CREATE TRIGGER res.trg_Noche_Inmutable ON res.ReservaHabitacionNoche INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50908, N'El precio pactado por noche es inmutable.', 1;
END
GO
CREATE TRIGGER res.trg_Pago_NoBorrar ON res.Pago INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50902, N'Los pagos no se eliminan: se anulan.', 1;
END
GO
CREATE TRIGGER res.trg_Cancelacion_Inmutable ON res.Cancelacion INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50903, N'El registro de una cancelación es inmutable.', 1;
END
GO
CREATE TRIGGER coc.trg_Pedido_NoBorrar ON coc.Pedido INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50904, N'Los pedidos no se eliminan: se cancelan.', 1;
END
GO
CREATE TRIGGER fac.trg_Factura_NoBorrar ON fac.Factura INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50905, N'Los comprobantes no se eliminan: se anulan con nota de crédito.', 1;
END
GO
CREATE TRIGGER fac.trg_FacturaDetalle_Inmutable ON fac.FacturaDetalle INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50906, N'El detalle de un comprobante es inmutable.', 1;
END
GO
CREATE TRIGGER aud.trg_Bitacora_Inmutable ON aud.Bitacora INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    THROW 50907, N'La bitácora no se modifica ni se elimina.', 1;
END
GO

-- 13. PROCEDIMIENTOS — PERSONA Y SEGURIDAD

/* Busca a la persona por su identificación o la crea. Si ya existe, el correo debe coincidir:
   evita que alguien que solo conoce una cédula ajena se "adueñe" de esa persona y de sus reservaciones. */
CREATE PROCEDURE dbo.sp_ObtenerOCrearPersona
    @TipoIdentificacion VARCHAR(15), @Identificacion VARCHAR(30), @Nombre VARCHAR(60), @Apellidos VARCHAR(100),
    @Correo VARCHAR(150), @Telefono VARCHAR(20) = NULL, @IdPersona INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @IdPersona = NULL;
    SELECT @IdPersona = IdPersona FROM dbo.Persona WITH (UPDLOCK, HOLDLOCK)
    WHERE TipoIdentificacion = @TipoIdentificacion AND Identificacion = @Identificacion;
    IF @IdPersona IS NULL
    BEGIN
        INSERT dbo.Persona(TipoIdentificacion, Identificacion, Nombre, Apellidos, Correo, Telefono)
        VALUES (@TipoIdentificacion, @Identificacion, @Nombre, @Apellidos, @Correo, @Telefono);
        SET @IdPersona = SCOPE_IDENTITY();
    END
    ELSE IF NOT EXISTS (SELECT 1 FROM dbo.Persona WHERE IdPersona = @IdPersona AND Correo = @Correo)
        THROW 50180, N'La identificación ya está registrada con otro correo. Verifique los datos de la persona.', 1;
END
GO
CREATE PROCEDURE seg.sp_ExigirPermiso @IdUsuario INT, @Modulo VARCHAR(30), @Accion CHAR(1)
AS
BEGIN
    SET NOCOUNT ON;
    IF seg.fn_TienePermiso(@IdUsuario, @Modulo, @Accion) = 0
    BEGIN
        DECLARE @msg NVARCHAR(200) = CONCAT(N'Acceso denegado al módulo ', @Modulo, N'.');
        THROW 50100, @msg, 1;
    END
END
GO
/* Crea el usuario genérico de una persona (IdUsuario = IdPersona). El backend envía el HASH, nunca la contraseña.
   - Rol de ámbito APP (cliente): autorregistro desde la app, no pide permiso
   - Rol de ámbito SISTEMA: solo un usuario con SEGURIDAD; el primer ADMIN se crea sin permiso (arranque) */
CREATE PROCEDURE seg.sp_CrearUsuario
    @IdPersona INT, @NombreUsuario VARCHAR(50), @PasswordHash VARCHAR(255), @CodigoRol VARCHAR(30),
    @IdUsuarioAdmin INT = NULL, @IdUsuario INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ambito VARCHAR(7) = (SELECT Ambito FROM seg.Rol WHERE Codigo = @CodigoRol AND Activo = 1);
    IF @Ambito IS NULL THROW 50105, N'El rol indicado no existe o está inactivo.', 1;
    IF @Ambito = 'SISTEMA'
    BEGIN
        IF EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                   JOIN seg.Usuario u ON u.IdUsuario = ur.IdUsuario WHERE r.Codigo = 'ADMIN' AND u.Activo = 1)
            EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'C';
        ELSE IF @CodigoRol <> 'ADMIN'
            THROW 50104, N'Primero debe crearse el usuario administrador.', 1;
    END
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
CREATE PROCEDURE seg.sp_AsignarRol @IdUsuarioAdmin INT, @IdUsuario INT, @CodigoRol VARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'E';
    IF @IdUsuarioAdmin = @IdUsuario THROW 50103, N'Un usuario no puede modificar sus propios roles.', 1;
    INSERT seg.UsuarioRol(IdUsuario, IdRol)
    SELECT @IdUsuario, r.IdRol FROM seg.Rol r
    WHERE r.Codigo = @CodigoRol AND r.Activo = 1
      AND NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = @IdUsuario AND ur.IdRol = r.IdRol);
    UPDATE seg.Usuario SET SecurityStamp = NEWID() WHERE IdUsuario = @IdUsuario;  -- obliga a renovar el token
END
GO
CREATE PROCEDURE seg.sp_QuitarRol @IdUsuarioAdmin INT, @IdUsuario INT, @CodigoRol VARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'E';
    IF @IdUsuarioAdmin = @IdUsuario THROW 50103, N'Un usuario no puede modificar sus propios roles.', 1;
    DELETE ur FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
    WHERE ur.IdUsuario = @IdUsuario AND r.Codigo = @CodigoRol;
    UPDATE seg.Usuario SET SecurityStamp = NEWID() WHERE IdUsuario = @IdUsuario;
END
GO
-- Mismo login para la app y la web: AccesoSistema / AccesoApp le dicen al backend qué puede abrir el usuario
CREATE PROCEDURE seg.sp_ObtenerUsuarioLogin @Login VARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.IdUsuario, u.NombreUsuario, p.Correo, p.Nombre, p.Apellidos, u.PasswordHash, u.SecurityStamp, u.Activo,
           u.DebeCambiarPassword, CAST(IIF(u.BloqueadoHasta > SYSDATETIME(), 1, 0) AS BIT) AS Bloqueado, u.BloqueadoHasta,
           CAST(CASE WHEN EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                                  WHERE ur.IdUsuario = u.IdUsuario AND r.Activo = 1 AND r.Ambito = 'SISTEMA') THEN 1 ELSE 0 END AS BIT) AS AccesoSistema,
           CAST(CASE WHEN EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                                  WHERE ur.IdUsuario = u.IdUsuario AND r.Activo = 1 AND r.Ambito = 'APP') THEN 1 ELSE 0 END AS BIT) AS AccesoApp
    FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    WHERE u.NombreUsuario = @Login OR p.Correo = @Login;
END
GO
-- Un solo registro y un solo contador de intentos para la app y la web (@Origen solo informa de dónde vino)
CREATE PROCEDURE seg.sp_RegistrarIntentoLogin @Login VARCHAR(150), @Exitoso BIT, @Origen VARCHAR(3),
                                              @Ip VARCHAR(45) = NULL, @Dispositivo VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @IdUsuario INT,
            @Max INT = CAST(dbo.fn_Param('MAX_INTENTOS_LOGIN') AS INT),
            @Min INT = CAST(dbo.fn_Param('MIN_BLOQUEO_LOGIN') AS INT),
            @MaxIp INT = CAST(dbo.fn_Param('MAX_INTENTOS_IP') AS INT),
            @VentanaIp INT = CAST(dbo.fn_Param('MIN_VENTANA_INTENTOS_IP') AS INT);
    SELECT @IdUsuario = u.IdUsuario FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    WHERE u.NombreUsuario = @Login OR p.Correo = @Login;
    INSERT seg.IntentoLogin(LoginIngresado, IdUsuario, Origen, Exitoso, IpOrigen, Dispositivo)
    VALUES (@Login, @IdUsuario, @Origen, @Exitoso, @Ip, @Dispositivo);
    IF @IdUsuario IS NOT NULL
    BEGIN
        IF @Exitoso = 1
            UPDATE seg.Usuario SET IntentosFallidos = 0, BloqueadoHasta = NULL, UltimoAcceso = SYSDATETIME()
            WHERE IdUsuario = @IdUsuario AND (BloqueadoHasta IS NULL OR BloqueadoHasta <= SYSDATETIME());
        ELSE
            UPDATE seg.Usuario
            SET IntentosFallidos = IIF(IntentosFallidos + 1 >= @Max, 0, IntentosFallidos + 1),
                BloqueadoHasta   = IIF(IntentosFallidos + 1 >= @Max, DATEADD(MINUTE, @Min, SYSDATETIME()), BloqueadoHasta)
            WHERE IdUsuario = @IdUsuario;
    END
    -- IpBloqueada = 1: el backend debe rechazar esa IP temporalmente (fuerza bruta: MAX_INTENTOS_IP en MIN_VENTANA_INTENTOS_IP)
    SELECT u.IntentosFallidos, u.BloqueadoHasta,
           CAST(IIF((SELECT COUNT(*) FROM seg.IntentoLogin WHERE IpOrigen = @Ip AND Exitoso = 0
                     AND Fecha > DATEADD(MINUTE, -@VentanaIp, SYSDATETIME())) >= @MaxIp, 1, 0) AS BIT) AS IpBloqueada
    FROM (SELECT 1 AS x) d LEFT JOIN seg.Usuario u ON u.IdUsuario = @IdUsuario;
END
GO
CREATE PROCEDURE seg.sp_ObtenerPermisos @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT m.Codigo AS Modulo, m.Nombre,
           CAST(MAX(CAST(rm.PuedeVer    AS INT)) AS BIT) AS PuedeVer,
           CAST(MAX(CAST(rm.PuedeCrear  AS INT)) AS BIT) AS PuedeCrear,
           CAST(MAX(CAST(rm.PuedeEditar AS INT)) AS BIT) AS PuedeEditar,
           CAST(MAX(CAST(rm.PuedeAnular AS INT)) AS BIT) AS PuedeAnular
    FROM seg.Usuario u
    JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario
    JOIN seg.Rol r         ON r.IdRol = ur.IdRol AND r.Activo = 1
    JOIN seg.RolModulo rm  ON rm.IdRol = r.IdRol
    JOIN seg.Modulo m      ON m.IdModulo = rm.IdModulo AND m.Activo = 1
    WHERE u.IdUsuario = @IdUsuario AND u.Activo = 1
    GROUP BY m.Codigo, m.Nombre;
END
GO
-- La vigencia la define DIAS_VIGENCIA_REFRESH_TOKEN; el backend usa la FechaExpiracion devuelta (por ejemplo, para la cookie)
CREATE PROCEDURE seg.sp_GuardarRefreshToken @IdUsuario INT, @TokenHash BINARY(32),
                                            @Ip VARCHAR(45) = NULL, @Dispositivo VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param('DIAS_VIGENCIA_REFRESH_TOKEN') AS INT), SYSDATETIME());
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHash, @Expira, @Ip, @Dispositivo);
    SELECT @Expira AS FechaExpiracion;
END
GO
-- Rotación: cada refresh token sirve UNA vez. Si alguien reutiliza uno viejo (robado), se cierran todas las sesiones
CREATE PROCEDURE seg.sp_RotarRefreshToken @TokenHashActual BINARY(32), @TokenHashNuevo BINARY(32), @Ip VARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Id BIGINT, @IdUsuario INT, @Revocado DATETIME2(0), @Exp DATETIME2(0), @Disp VARCHAR(100),
            @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param('DIAS_VIGENCIA_REFRESH_TOKEN') AS INT), SYSDATETIME());
    BEGIN TRAN;
    SELECT @Id = IdRefreshToken, @IdUsuario = IdUsuario, @Revocado = FechaRevocacion, @Exp = FechaExpiracion, @Disp = Dispositivo
    FROM seg.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE TokenHash = @TokenHashActual;
    IF @Id IS NULL BEGIN ROLLBACK; THROW 50110, N'Token inválido.', 1; END
    IF @Revocado IS NOT NULL
    BEGIN
        UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaRevocacion IS NULL;
        UPDATE seg.Usuario SET SecurityStamp = NEWID() WHERE IdUsuario = @IdUsuario;
        COMMIT;
        THROW 50111, N'Token reutilizado: por seguridad se cerraron todas las sesiones del usuario.', 1;
    END
    IF @Exp <= SYSDATETIME() OR NOT EXISTS (SELECT 1 FROM seg.Usuario WHERE IdUsuario = @IdUsuario AND Activo = 1)
    BEGIN ROLLBACK; THROW 50112, N'Sesión expirada.', 1; END
    UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME(), ReemplazadoPor = @TokenHashNuevo WHERE IdRefreshToken = @Id;
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHashNuevo, @Expira, @Ip, @Disp);
    COMMIT;
    SELECT IdUsuario, SecurityStamp, @Expira AS FechaExpiracion FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END
GO
CREATE PROCEDURE seg.sp_CerrarSesion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaRevocacion IS NULL;
END
GO

-- 14. PROCEDIMIENTOS — RESERVAS

/* Registro de cliente:
   - Con @NombreUsuario y @PasswordHash: autorregistro en la app (crea Persona + Cliente + Usuario con rol CLIENTE)
   - Sin ellos: cliente registrado en recepción (solo Persona + Cliente)
   - Si la persona ya existía (por ejemplo, es empleado), se reutiliza: no se duplican sus datos */
CREATE PROCEDURE res.sp_RegistrarCliente
    @TipoIdentificacion VARCHAR(15), @Identificacion VARCHAR(30), @Nombre VARCHAR(60), @Apellidos VARCHAR(100),
    @Correo VARCHAR(150), @Telefono VARCHAR(20) = NULL,
    @NombreUsuario VARCHAR(50) = NULL, @PasswordHash VARCHAR(255) = NULL, @IdCliente INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdUsuario INT;
    IF (@NombreUsuario IS NULL AND @PasswordHash IS NOT NULL) OR (@NombreUsuario IS NOT NULL AND @PasswordHash IS NULL)
        THROW 50181, N'Para crear la cuenta de la app se necesitan el nombre de usuario y la contraseña.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC dbo.sp_ObtenerOCrearPersona @TipoIdentificacion, @Identificacion, @Nombre, @Apellidos, @Correo, @Telefono,
             @IdPersona = @IdCliente OUTPUT;
        IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente)
            INSERT res.Cliente(IdCliente) VALUES (@IdCliente);
        IF @NombreUsuario IS NOT NULL
            EXEC seg.sp_CrearUsuario @IdPersona = @IdCliente, @NombreUsuario = @NombreUsuario, @PasswordHash = @PasswordHash,
                 @CodigoRol = 'CLIENTE', @IdUsuario = @IdUsuario OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
-- Candado global de disponibilidad: serializa reservas/cambios simultáneos (nadie gana la misma habitación)
CREATE PROCEDURE res.sp_BloquearDisponibilidad
AS
BEGIN
    DECLARE @r INT, @Espera INT = CAST(dbo.fn_Param('SEG_ESPERA_DISPONIBILIDAD') * 1000 AS INT);
    EXEC @r = sp_getapplock @Resource = N'HotelDB.Disponibilidad', @LockMode = N'Exclusive',
                            @LockOwner = N'Transaction', @LockTimeout = @Espera;
    IF @r < 0 THROW 50006, N'El sistema está procesando otra reservación. Intente nuevamente.', 1;
END
GO
-- Reglas de fechas de una estadía nueva (las usan la búsqueda y la creación de reservaciones)
CREATE PROCEDURE res.sp_ValidarFechasReserva @FechaEntrada DATE, @FechaSalida DATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE), @m NVARCHAR(200),
            @MinNoches INT = CAST(dbo.fn_Param('MIN_NOCHES_RESERVA') AS INT),
            @MaxDias   INT = CAST(dbo.fn_Param('DIAS_MAX_ANTICIPACION_RESERVA') AS INT);
    IF @FechaEntrada IS NULL OR @FechaSalida IS NULL OR @FechaSalida <= @FechaEntrada OR @FechaEntrada < @Hoy
        THROW 50001, N'Rango de fechas inválido.', 1;
    IF DATEDIFF(DAY, @FechaEntrada, @FechaSalida) < @MinNoches
    BEGIN
        SET @m = CONCAT(N'La estadía mínima es de ', @MinNoches, N' noche(s).');
        THROW 50007, @m, 1;
    END
    IF DATEDIFF(DAY, @Hoy, @FechaEntrada) > @MaxDias
    BEGIN
        SET @m = CONCAT(N'Solo se puede reservar con un máximo de ', @MaxDias, N' días de anticipación.');
        THROW 50008, @m, 1;
    END
END
GO
/* Congela el precio de cada noche de una línea (tarifa base pactada × temporada).
   Si la línea viene de otra (cambio de habitación u ocupación), hereda el % de temporada que ya se había pactado. */
CREATE PROCEDURE res.sp_GenerarNoches @IdReservaHabitacion INT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT res.ReservaHabitacionNoche(IdReservaHabitacion, Fecha, IdTemporada, PorcentajeAjuste, PrecioNoche, PrecioPersonaExtra)
    SELECT lin.IdReservaHabitacion, f.Fecha, aj.IdTemporada, aj.Pct,
           ROUND(lin.PrecioNoche        * (100 + aj.Pct) / 100, 2),
           ROUND(lin.PrecioPersonaExtra * (100 + aj.Pct) / 100, 2)
    FROM res.ReservaHabitacion lin
    CROSS APPLY dbo.fn_Fechas(lin.FechaDesde, lin.FechaHasta) f
    OUTER APPLY (SELECT n.IdTemporada, n.PorcentajeAjuste FROM res.ReservaHabitacionNoche n
                 WHERE n.IdReservaHabitacion = lin.IdReservaHabitacionOrigen AND n.Fecha = f.Fecha) o
    OUTER APPLY hab.fn_AjusteTemporada(f.Fecha) t
    CROSS APPLY (SELECT IIF(o.PorcentajeAjuste IS NOT NULL, o.IdTemporada, t.IdTemporada) AS IdTemporada,
                        COALESCE(o.PorcentajeAjuste, t.PorcentajeAjuste, 0)          AS Pct) aj
    WHERE lin.IdReservaHabitacion = @IdReservaHabitacion
      AND NOT EXISTS (SELECT 1 FROM res.ReservaHabitacionNoche x
                      WHERE x.IdReservaHabitacion = lin.IdReservaHabitacion AND x.Fecha = f.Fecha);
END
GO
/* Arma el plan de abonos con los parámetros y reparte lo ya pagado (FIFO):
   1) ANTICIPO = AnticipoRequerido, vence con la reservación pendiente
   2) el resto en cuotas de al menos PCT_ABONO_MINIMO % del total, hasta CANTIDAD_MAX_ABONOS cuotas en total,
      repartidas entre hoy y DIAS_LIMITE_SALDO días antes del check-in, separadas al menos DIAS_MIN_ENTRE_ABONOS días
   3) si ya no hay tiempo (o la estadía está en curso), el saldo vence al check-out */
CREATE PROCEDURE res.sp_GenerarPlanAbonos @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Estado VARCHAR(12), @Total DECIMAL(12,2), @Anticipo DECIMAL(12,2), @Entrada DATE, @Salida DATE,
            @LimiteAnticipo DATETIME2(0), @Ahora DATETIME2(0) = SYSDATETIME(),
            @MaxAbonos INT      = CAST(dbo.fn_Param('CANTIDAD_MAX_ABONOS') AS INT),
            @PctMin DECIMAL(9,4) = dbo.fn_Param('PCT_ABONO_MINIMO'),
            @Dias INT           = CAST(dbo.fn_Param('DIAS_LIMITE_SALDO') AS INT),
            @HoraIn INT         = CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
            @HoraOut INT        = CAST(dbo.fn_Param('HORA_CHECKOUT') AS INT),
            @DiasMin INT        = CAST(dbo.fn_Param('DIAS_MIN_ENTRE_ABONOS') AS INT);
    SELECT @Estado = Estado, @Total = Total, @Anticipo = AnticipoRequerido, @Entrada = FechaEntrada, @Salida = FechaSalida,
           @LimiteAnticipo = COALESCE(FechaExpiracion, FechaCreacion)
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL OR @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') RETURN;

    DELETE res.Abono WHERE IdReserva = @IdReserva;      -- el plan se rehace; lo pagado se vuelve a repartir al final
    IF @Total <= 0 RETURN;

    DECLARE @Num INT = 0, @Resto DECIMAL(12,2) = @Total - @Anticipo,
            @LimiteSaldo DATETIME2(0) = DATEADD(HOUR, @HoraIn, CAST(DATEADD(DAY, -@Dias, @Entrada) AS DATETIME2(0))),
            @AlSalir     DATETIME2(0) = DATEADD(HOUR, @HoraOut, CAST(@Salida AS DATETIME2(0)));
    IF @Anticipo > 0
    BEGIN
        SET @Num = 1;
        INSERT res.Abono(IdReserva, Numero, Concepto, MontoProgramado, FechaLimite)
        VALUES (@IdReserva, 1, 'ANTICIPO', @Anticipo, @LimiteAnticipo);
    END
    IF @Resto > 0
    BEGIN
        DECLARE @N INT = 1, @i INT = 1, @Cuota DECIMAL(12,2), @Minutos INT = 0,
                @HayTiempo BIT = IIF(@Estado <> 'CHECKIN' AND @LimiteSaldo > @Ahora, 1, 0);
        IF @HayTiempo = 1
        BEGIN
            SET @N = @MaxAbonos - @Num;
            IF @PctMin > 0 AND @N > FLOOR(@Resto * 100 / @Total / @PctMin) SET @N = FLOOR(@Resto * 100 / @Total / @PctMin);
            IF @DiasMin > 0 AND @N > DATEDIFF(DAY, @Ahora, @LimiteSaldo) / @DiasMin
                SET @N = DATEDIFF(DAY, @Ahora, @LimiteSaldo) / @DiasMin;                       -- separación mínima entre cuotas
            IF @N < 1 SET @N = 1;
            SET @Minutos = DATEDIFF(MINUTE, @Ahora, @LimiteSaldo);
        END
        SET @Cuota = ROUND(@Resto / @N, 2);
        WHILE @i <= @N
        BEGIN
            INSERT res.Abono(IdReserva, Numero, Concepto, MontoProgramado, FechaLimite)
            VALUES (@IdReserva, @Num + @i, IIF(@i = @N, 'SALDO', 'ABONO'),
                    IIF(@i = @N, @Resto - @Cuota * (@N - 1), @Cuota),
                    IIF(@HayTiempo = 1, DATEADD(MINUTE, CAST(CAST(@Minutos AS BIGINT) * @i / @N AS INT), @Ahora), @AlSalir));
            SET @i += 1;
        END
    END
    UPDATE a SET MontoPagado = d.Pagado,
                 Estado    = CASE WHEN d.Pagado >= a.MontoProgramado THEN 'PAGADO'
                                  WHEN a.FechaLimite < @Ahora THEN 'VENCIDO' ELSE 'PENDIENTE' END,
                 FechaPago = CASE WHEN d.Pagado >= a.MontoProgramado THEN @Ahora END
    FROM res.Abono a JOIN res.fn_DistribucionAbonos(@IdReserva) d ON d.IdAbono = a.IdAbono;
END
GO
-- Recalcula montos de líneas (noche por noche), descuento, impuesto, total, anticipo y plan de abonos
CREATE PROCEDURE res.sp_RecalcularReserva @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Sub DECIMAL(12,2), @PctAnt DECIMAL(5,2), @IdDesc INT, @Desc DECIMAL(12,2),
            @Imp DECIMAL(12,2), @Tot DECIMAL(12,2), @IVA DECIMAL(9,4) = dbo.fn_Param('PCT_IVA');
    UPDATE lin SET MontoTotal = s.Monto
    FROM res.ReservaHabitacion lin
    CROSS APPLY (SELECT CAST(ISNULL(SUM(n.PrecioNoche), 0) + ISNULL(SUM(n.PrecioPersonaExtra), 0) * lin.PersonasExtra AS DECIMAL(12,2)) AS Monto
                 FROM res.ReservaHabitacionNoche n
                 WHERE n.IdReservaHabitacion = lin.IdReservaHabitacion AND n.Fecha >= lin.FechaDesde AND n.Fecha < lin.FechaHasta) s
    WHERE lin.IdReserva = @IdReserva AND lin.MontoTotal <> s.Monto;

    SELECT @PctAnt = PorcentajeAnticipo, @IdDesc = IdDescuento FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT @Sub = ISNULL(SUM(MontoTotal), 0) FROM res.ReservaHabitacion WHERE IdReserva = @IdReserva AND Estado <> 'CANCELADA';
    SET @Desc = res.fn_MontoDescuento(@IdDesc, @Sub);
    SET @Imp  = ROUND((@Sub - @Desc) * @IVA / 100, 2);
    SET @Tot  = @Sub - @Desc + @Imp;
    UPDATE res.Reserva
    SET Subtotal = @Sub, MontoDescuento = @Desc, MontoImpuesto = @Imp, Total = @Tot,
        AnticipoRequerido = ROUND(@Tot * @PctAnt / 100, 2), FechaModificacion = SYSDATETIME()
    WHERE IdReserva = @IdReserva;
    EXEC res.sp_GenerarPlanAbonos @IdReserva;
END
GO
-- Ejecutar cada minuto (Agente SQL o servicio del backend): expira pendientes, marca no-show y abonos vencidos
CREATE PROCEDURE res.sp_MantenimientoReservas @Silencioso BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Af TABLE (IdReserva INT PRIMARY KEY, NuevoEstado VARCHAR(12));
    DECLARE @Venc TABLE (IdAbono INT PRIMARY KEY);
    DECLARE @tc INT = @@TRANCOUNT, @Id INT, @Monto DECIMAL(12,2), @IdFac INT,
            @PctNoShow DECIMAL(5,2) = dbo.fn_Param('PCT_PENALIZACION_NO_SHOW'), @DescNoShow VARCHAR(200);
    SET @DescNoShow = CONCAT('Penalización por no presentarse (', @PctNoShow, '% de lo pagado)');
    IF @tc = 0 BEGIN TRAN;
    UPDATE res.Reserva SET Estado = 'EXPIRADA', FechaModificacion = SYSDATETIME()
    OUTPUT inserted.IdReserva, inserted.Estado INTO @Af
    WHERE Estado = 'PENDIENTE' AND FechaExpiracion < SYSDATETIME();
    -- No-show: se retiene PCT_PENALIZACION_NO_SHOW % de lo pagado (si es menos de 100, el resto queda a favor del cliente para reembolso)
    UPDATE res.Reserva SET Estado = 'NO_SHOW', FechaModificacion = SYSDATETIME()
    OUTPUT inserted.IdReserva, inserted.Estado INTO @Af
    WHERE Estado = 'CONFIRMADA' AND FechaEntrada < CAST(SYSDATETIME() AS DATE);
    UPDATE lin SET Estado = 'CANCELADA'
    FROM res.ReservaHabitacion lin JOIN @Af a ON a.IdReserva = lin.IdReserva
    WHERE lin.Estado = 'ACTIVA';
    UPDATE ab SET Estado = 'ANULADO'
    FROM res.Abono ab JOIN @Af a ON a.IdReserva = ab.IdReserva
    WHERE ab.Estado IN ('PENDIENTE','VENCIDO');

    -- Lo retenido en un no-show se factura como penalización (antes quedaba cobrado pero sin comprobante)
    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT r.IdReserva, x.Retenido FROM @Af a JOIN res.Reserva r ON r.IdReserva = a.IdReserva
        CROSS APPLY (SELECT CAST(ROUND(r.MontoPagado * @PctNoShow / 100, 2) AS DECIMAL(12,2)) AS Retenido) x
        WHERE a.NuevoEstado = 'NO_SHOW' AND x.Retenido > 0;
    OPEN cur;
    FETCH NEXT FROM cur INTO @Id, @Monto;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC fac.sp_FacturarPenalizacion @Id, @Monto, @DescNoShow, NULL, @IdFac OUTPUT;
        FETCH NEXT FROM cur INTO @Id, @Monto;
    END
    CLOSE cur; DEALLOCATE cur;

    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' expirada'),
           N'Su reservación expiró porque no se recibió el anticipo a tiempo. Las habitaciones fueron liberadas.',
           'RESERVA_EXPIRADA', r.IdReserva
    FROM @Af a JOIN res.Reserva r ON r.IdReserva = a.IdReserva JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    WHERE a.NuevoEstado = 'EXPIRADA';

    -- Cuotas del plan de abonos que vencieron sin pagarse
    UPDATE ab SET Estado = 'VENCIDO'
    OUTPUT inserted.IdAbono INTO @Venc
    FROM res.Abono ab JOIN res.Reserva r ON r.IdReserva = ab.IdReserva
    WHERE ab.Estado = 'PENDIENTE' AND ab.FechaLimite < SYSDATETIME() AND r.Estado IN ('CONFIRMADA','CHECKIN');
    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT pe.Correo, CONCAT(N'Abono vencido de la reserva ', r.CodigoReserva),
           CONCAT(N'El abono #', ab.Numero, N' por ', FORMAT(ab.SaldoPendiente, 'N2'), N' venció el ',
                  FORMAT(ab.FechaLimite, 'dd/MM/yyyy HH:mm'), N'. Saldo total pendiente: ', FORMAT(r.SaldoTotal, 'N2'), N'.'),
           'ABONO_VENCIDO', ab.IdAbono
    FROM @Venc v JOIN res.Abono ab ON ab.IdAbono = v.IdAbono
    JOIN res.Reserva r ON r.IdReserva = ab.IdReserva JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente;
    IF @tc = 0 COMMIT;
    IF @Silencioso = 0 SELECT NuevoEstado, COUNT(*) AS Cantidad FROM @Af GROUP BY NuevoEstado;
END
GO
-- Disponibilidad con precio por temporada, características y amenidades de cada habitación
CREATE PROCEDURE res.sp_BuscarDisponibilidad @FechaEntrada DATE, @FechaSalida DATE, @Personas TINYINT, @IdTipoHabitacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    EXEC res.sp_MantenimientoReservas @Silencioso = 1;
    SELECT h.IdHabitacion, h.Codigo, e.Nombre AS Edificio, p.Numero AS Piso, t.IdTipoHabitacion, t.Nombre AS Tipo, t.Descripcion,
           t.CapacidadBase, t.CapacidadMaxima, t.CantidadCamas, t.TipoCama, t.MetrosCuadrados,
           t.PrecioNoche AS PrecioBaseNoche, t.PrecioPersonaExtra AS PrecioBasePersonaExtra,
           hab.fn_CotizarHospedaje(t.IdTipoHabitacion, @FechaEntrada, @FechaSalida, @Personas) AS SubtotalEstimado,
           (SELECT v.Codigo, v.Nombre, v.EsExtra FROM hab.vw_AmenidadesHabitacion v
            WHERE v.IdHabitacion = h.IdHabitacion FOR JSON PATH) AS Amenidades
    FROM hab.Habitacion h
    JOIN hab.Piso p           ON p.IdPiso = h.IdPiso
    JOIN hab.Edificio e       ON e.IdEdificio = p.IdEdificio
    JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
    WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Personas
      AND (@IdTipoHabitacion IS NULL OR t.IdTipoHabitacion = @IdTipoHabitacion)
      AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
    ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.Codigo;
END
GO
/* @Habitaciones (JSON): [{"IdHabitacion":null,"IdTipoHabitacion":2,"Adultos":2,"Ninos":1}, ...]
   - IdHabitacion = habitación específica elegida en la app/web
   - Si es null se asigna automáticamente la más adecuada del tipo pedido (o cualquiera con capacidad)
   @CodigoDescuento: código promocional opcional. Los descuentos no son acumulables: si el cliente es frecuente
   se aplica el que más le rebaje del hospedaje. */
CREATE PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario);
        SET @IdReserva = SCOPE_IDENTITY();

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', FORMAT(r.Total, 'N2'), N'. Anticipo requerido: ', FORMAT(r.AnticipoRequerido, 'N2'),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
/* Aplica o reemplaza el descuento de una reservación (no son acumulables).
   - Cliente desde la app: solo códigos promocionales y solo si le rebaja más que el que ya tiene
   - Personal: cualquier descuento vigente (cortesías incluidas), con permiso RESERVAS/E */
CREATE PROCEDURE res.sp_AplicarDescuento
    @IdReserva INT, @IdDescuento INT = NULL, @CodigoDescuento VARCHAR(30) = NULL,
    @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(12), @IdCliente INT, @Entrada DATE, @Salida DATE, @Actual INT, @Sub DECIMAL(12,2);
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'E';
    IF @IdDescuento IS NULL SELECT @IdDescuento = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        SELECT @Estado = Estado, @IdCliente = IdCliente, @Entrada = FechaEntrada, @Salida = FechaSalida,
               @Actual = IdDescuento, @Sub = Subtotal
        FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND NOT EXISTS (SELECT 1 FROM res.Descuento WHERE IdDescuento = @IdDescuento AND Clase = 'PROMOCION')
            THROW 50152, N'Desde la app solo se pueden aplicar códigos promocionales.', 1;
        IF @IdDescuento IS NULL OR res.fn_DescuentoAplicable(@IdDescuento, @IdCliente, @Entrada, @Salida, @IdReserva) = 0
            THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @Actual IS NOT NULL
           AND res.fn_MontoDescuento(@Actual, @Sub) >= res.fn_MontoDescuento(@IdDescuento, @Sub)
            THROW 50153, N'La reservación ya tiene un descuento igual o mejor (los descuentos no son acumulables).', 1;
        UPDATE res.Reserva SET IdDescuento = @IdDescuento, FechaModificacion = SYSDATETIME() WHERE IdReserva = @IdReserva;
        EXEC res.sp_RecalcularReserva @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT r.CodigoReserva, d.Nombre AS Descuento, r.Subtotal, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.MontoPagado, r.SaldoTotal
    FROM res.Reserva r JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
END
GO
CREATE PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
/* "Vinieron 2 y ahora son 4":
   - Si caben en la habitación: recalcula el cargo por persona extra y devuelve cuánto anticipo falta
   - Si no caben: error indicando que debe cambiar de habitación o agregar otra
   - Si la estadía ya está en curso, las noches ya usadas se cobran con la ocupación anterior */
CREATE PROCEDURE res.sp_ModificarHuespedes @IdReservaHabitacion INT, @Adultos TINYINT, @Ninos TINYINT, @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @EstadoRes VARCHAR(12), @Desde DATE, @Hasta DATE, @CapMax TINYINT, @CodHab VARCHAR(10),
            @TotalAntes DECIMAL(12,2), @Hoy DATE = CAST(SYSDATETIME() AS DATE), @Nueva INT;
    IF @Adultos < 1 THROW 50022, N'Debe haber al menos un adulto.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        SELECT @IdReserva = lin.IdReserva, @EstadoRes = r.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta,
               @CapMax = t.CapacidadMaxima, @CodHab = h.Codigo, @TotalAntes = r.Total
        FROM res.ReservaHabitacion lin
        JOIN res.Reserva r        ON r.IdReserva = lin.IdReserva
        JOIN hab.Habitacion h     ON h.IdHabitacion = lin.IdHabitacion
        JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion AND lin.Estado = 'ACTIVA';
        IF @IdReserva IS NULL THROW 50020, N'La línea de reservación no existe o no está activa.', 1;
        IF @EstadoRes NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
        IF @Adultos + @Ninos > @CapMax
        BEGIN
            DECLARE @m NVARCHAR(300) = CONCAT(N'La habitación ', @CodHab, N' admite máximo ', @CapMax,
                                              N' personas. Debe cambiar de habitación o agregar otra a la reservación.');
            THROW 50023, @m, 1;
        END
        IF @EstadoRes = 'CHECKIN' AND @Hoy > @Desde AND @Hoy < @Hasta
        BEGIN
            UPDATE res.ReservaHabitacion SET FechaHasta = @Hoy, Estado = 'CAMBIADA', MotivoCambio = 'Cambio de ocupación'
            WHERE IdReservaHabitacion = @IdReservaHabitacion;
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase,
                                         PrecioNoche, PrecioPersonaExtra, IdReservaHabitacionOrigen, MotivoCambio)
            SELECT IdReserva, IdHabitacion, @Hoy, @Hasta, @Adultos, @Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra,
                   IdReservaHabitacion, 'Cambio de ocupación'
            FROM res.ReservaHabitacion WHERE IdReservaHabitacion = @IdReservaHabitacion;
            SET @Nueva = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @Nueva;              -- hereda el precio de temporada pactado
            UPDATE hab.TarjetaHabitacion SET IdReservaHabitacion = @Nueva
            WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA';
        END
        ELSE
            UPDATE res.ReservaHabitacion SET Adultos = @Adultos, Ninos = @Ninos WHERE IdReservaHabitacion = @IdReservaHabitacion;

        EXEC res.sp_RecalcularReserva @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT CodigoReserva, @TotalAntes AS TotalAnterior, Total AS TotalNuevo, Total - @TotalAntes AS Diferencia,
           AnticipoRequerido, MontoPagado, SaldoAnticipo AS AnticipoAdicionalPorPagar, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
END
GO
-- Cambio de habitación (antes o durante la estadía). Sin @IdHabitacionNueva se asigna automáticamente
CREATE PROCEDURE res.sp_CambiarHabitacion
    @IdReservaHabitacion INT, @IdHabitacionNueva INT = NULL, @Adultos TINYINT = NULL, @Ninos TINYINT = NULL,
    @Motivo VARCHAR(200), @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @EstadoRes VARCHAR(12), @Desde DATE, @Hasta DATE, @IdHabAnt INT, @IdTipoAnt INT,
            @Ad INT, @Ni INT, @Efectiva DATE, @Hoy DATE = CAST(SYSDATETIME() AS DATE), @TotalAntes DECIMAL(12,2), @Nueva INT;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        SELECT @IdReserva = lin.IdReserva, @EstadoRes = r.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta,
               @IdHabAnt = lin.IdHabitacion, @IdTipoAnt = h.IdTipoHabitacion,
               @Ad = ISNULL(@Adultos, lin.Adultos), @Ni = ISNULL(@Ninos, lin.Ninos), @TotalAntes = r.Total
        FROM res.ReservaHabitacion lin
        JOIN res.Reserva r    ON r.IdReserva = lin.IdReserva
        JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion AND lin.Estado = 'ACTIVA';
        IF @IdReserva IS NULL THROW 50020, N'La línea de reservación no existe o no está activa.', 1;
        IF @EstadoRes NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
        SET @Efectiva = IIF(@EstadoRes = 'CHECKIN' AND @Hoy > @Desde, @Hoy, @Desde);
        IF @Efectiva >= @Hasta THROW 50024, N'La estadía en esa habitación ya terminó.', 1;
        IF @IdHabitacionNueva = @IdHabAnt THROW 50025, N'La habitación nueva debe ser distinta a la actual.', 1;

        IF @IdHabitacionNueva IS NOT NULL
        BEGIN
            IF res.fn_HabitacionDisponible(@IdHabitacionNueva, @Efectiva, @Hasta, NULL) = 0
                THROW 50011, N'La habitación seleccionada no está disponible para esas fechas.', 1;
        END
        ELSE
        BEGIN
            SELECT TOP (1) @IdHabitacionNueva = h.IdHabitacion
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.Activa = 1 AND t.Activo = 1 AND h.IdHabitacion <> @IdHabAnt AND t.CapacidadMaxima >= @Ad + @Ni
              AND (@EstadoRes <> 'CHECKIN' OR h.Estado = 'DISPONIBLE')
              AND res.fn_HabitacionDisponible(h.IdHabitacion, @Efectiva, @Hasta, NULL) = 1
            ORDER BY IIF(t.IdTipoHabitacion = @IdTipoAnt, 0, 1), t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
            IF @IdHabitacionNueva IS NULL THROW 50010, N'No hay habitaciones disponibles para el cambio (hotel lleno).', 1;
        END
        IF @EstadoRes = 'CHECKIN' AND EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacionNueva AND Estado <> 'DISPONIBLE')
            THROW 50026, N'La habitación nueva no está lista (ocupada, en limpieza o mantenimiento).', 1;

        IF @Efectiva = @Desde
            UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA', MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;
        ELSE
            UPDATE res.ReservaHabitacion SET Estado = 'CAMBIADA', FechaHasta = @Efectiva, MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;

        INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase,
                                     PrecioNoche, PrecioPersonaExtra, IdReservaHabitacionOrigen, MotivoCambio)
        SELECT @IdReserva, h.IdHabitacion, @Efectiva, @Hasta, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra,
               @IdReservaHabitacion, @Motivo
        FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
        WHERE h.IdHabitacion = @IdHabitacionNueva;
        SET @Nueva = SCOPE_IDENTITY();
        EXEC res.sp_GenerarNoches @Nueva;                  -- tarifa del tipo nuevo con el % de temporada ya pactado

        -- Las tarjetas/QR de la habitación anterior dejan de abrir
        UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
        WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA';
        IF @EstadoRes = 'CHECKIN'
        BEGIN
            UPDATE hab.Habitacion SET Estado = 'LIMPIEZA' WHERE IdHabitacion = @IdHabAnt;
            UPDATE hab.Habitacion SET Estado = 'OCUPADA'  WHERE IdHabitacion = @IdHabitacionNueva;
        END
        EXEC res.sp_RecalcularReserva @IdReserva;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cambio en su reserva ', r.CodigoReserva),
               CONCAT(N'Su habitación fue cambiada a la ', h.Codigo, N' desde el ', CONVERT(CHAR(10), @Efectiva, 103),
                      N'. Nuevo total: ', FORMAT(r.Total, 'N2'), N'.'), 'CAMBIO_RESERVA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
        CROSS JOIN hab.Habitacion h WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.CodigoReserva, h.Codigo AS HabitacionNueva, @TotalAntes AS TotalAnterior, r.Total AS TotalNuevo,
           r.Total - @TotalAntes AS Diferencia, r.AnticipoRequerido, r.MontoPagado,
           r.SaldoAnticipo AS AnticipoAdicionalPorPagar, r.SaldoTotal
    FROM res.Reserva r CROSS JOIN hab.Habitacion h
    WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
END
GO
-- Vista previa para mostrar al cliente ANTES de confirmar la cancelación
CREATE PROCEDURE res.sp_SimularCancelacion @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT * FROM res.fn_CalculoCancelacion(@IdReserva, SYSDATETIME());
END
GO
CREATE PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica VARCHAR(80), PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
        SELECT @IdReserva, 'REEMBOLSO', @MetodoReembolso, MontoReembolso, 'CANCELACION', @IdUsuario
        FROM @Calc WHERE MontoReembolso > 0;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', FORMAT(k.MontoPagado, 'N2'), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      FORMAT(k.MontoRetenido, 'N2'), N'). Reembolso: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1, N' Se aplicó el beneficio de cliente frecuente.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM @Calc;
END
GO

-- 15. PROCEDIMIENTOS — HABITACIONES, RECEPCIÓN Y TARJETAS

-- Asigna o quita una amenidad a un tipo de habitación (todas sus habitaciones) o a una habitación puntual
CREATE PROCEDURE hab.sp_ConfigurarAmenidad @IdAmenidad INT, @Asignar BIT, @IdTipoHabitacion INT = NULL, @IdHabitacion INT = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF (@IdTipoHabitacion IS NULL AND @IdHabitacion IS NULL) OR (@IdTipoHabitacion IS NOT NULL AND @IdHabitacion IS NOT NULL)
        THROW 50141, N'Indique el tipo de habitación o la habitación (solo uno de los dos).', 1;
    IF @IdTipoHabitacion IS NOT NULL
    BEGIN
        IF @Asignar = 1
            INSERT hab.TipoHabitacionAmenidad(IdTipoHabitacion, IdAmenidad)
            SELECT @IdTipoHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad;
    END
    ELSE
    BEGIN
        IF @Asignar = 1
            INSERT hab.HabitacionAmenidad(IdHabitacion, IdAmenidad)
            SELECT @IdHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad;
    END
END
GO
CREATE PROCEDURE hab.sp_CambiarEstadoHabitacion @IdHabitacion INT, @Estado VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF @Estado = 'OCUPADA' THROW 50047, N'El estado OCUPADA solo lo asigna el check-in.', 1;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
        THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
    IF @Estado = 'FUERA_SERVICIO' AND EXISTS (
               SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
    UPDATE hab.Habitacion SET Estado = @Estado WHERE IdHabitacion = @IdHabitacion;
END
GO
CREATE PROCEDURE hab.sp_CheckIn @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'E';
    DECLARE @Estado VARCHAR(12), @Entrada DATE, @Salida DATE, @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @Entrada = FechaEntrada, @Salida = FechaSalida
        FROM res.Reserva WITH (UPDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @Estado <> 'CONFIRMADA' THROW 50040, N'Solo se hace check-in de reservaciones CONFIRMADAS (anticipo pagado).', 1;
        IF @Hoy < @Entrada OR @Hoy >= @Salida THROW 50041, N'El check-in solo puede hacerse dentro de las fechas reservadas.', 1;
        IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
                   WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA' AND lin.FechaDesde <= @Hoy AND h.Estado <> 'DISPONIBLE')
            THROW 50042, N'Alguna habitación asignada no está lista. Asigne otra con el cambio de habitación.', 1;
        UPDATE res.Reserva SET Estado = 'CHECKIN', FechaModificacion = SYSDATETIME() WHERE IdReserva = @IdReserva;
        UPDATE h SET Estado = 'OCUPADA'
        FROM hab.Habitacion h JOIN res.ReservaHabitacion lin ON lin.IdHabitacion = h.IdHabitacion
        WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA' AND lin.FechaDesde <= @Hoy;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos + lin.Ninos AS Personas
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
    WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA';
END
GO
/* Tarjeta / QR: el backend genera un token aleatorio (32 bytes), lo pone en el QR y envía SOLO su SHA-256.
   Si alguien roba la base, los hashes no sirven para abrir habitaciones. */
CREATE PROCEDURE hab.sp_EmitirTarjeta @IdReservaHabitacion INT, @TokenQRHash BINARY(32), @CodigoTarjeta VARCHAR(20), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'C';
    INSERT hab.TarjetaHabitacion(IdReservaHabitacion, IdHabitacion, CodigoTarjeta, TokenQRHash, ValidaDesde, ValidaHasta, EmitidaPor)
    SELECT lin.IdReservaHabitacion, lin.IdHabitacion, @CodigoTarjeta, @TokenQRHash, SYSDATETIME(),
           DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKOUT') AS INT), CAST(lin.FechaHasta AS DATETIME2(0))), @IdUsuario
    FROM res.ReservaHabitacion lin WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
    IF @@ROWCOUNT = 0 THROW 50020, N'La línea de reservación no existe.', 1;
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS IdTarjeta;
END
GO
CREATE PROCEDURE hab.sp_RevocarTarjeta @IdTarjeta INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'E';
    UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME() WHERE IdTarjeta = @IdTarjeta AND Estado = 'ACTIVA';
END
GO
-- Lo llama la cerradura/lector o la app al escanear el QR
CREATE PROCEDURE hab.sp_ValidarAcceso @TokenQRHash BINARY(32), @IdHabitacion INT, @Medio VARCHAR(10) = 'QR'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @IdTarjeta INT, @Motivo VARCHAR(100), @Ahora DATETIME2(0) = SYSDATETIME(), @Hasta DATETIME2(0);
    SELECT @IdTarjeta = t.IdTarjeta, @Hasta = t.ValidaHasta,
           @Motivo = CASE WHEN t.Estado <> 'ACTIVA'                              THEN 'Tarjeta revocada o expirada'
                          WHEN t.IdHabitacion <> @IdHabitacion                   THEN 'La tarjeta no corresponde a esta habitación'
                          WHEN @Ahora NOT BETWEEN t.ValidaDesde AND t.ValidaHasta THEN 'Fuera del periodo de validez'
                          WHEN lin.Estado <> 'ACTIVA' OR r.Estado <> 'CHECKIN'   THEN 'La estadía no está activa'
                          ELSE NULL END
    FROM hab.TarjetaHabitacion t
    JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
    JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE t.TokenQRHash = @TokenQRHash;
    IF @IdTarjeta IS NULL SET @Motivo = 'Tarjeta desconocida';
    IF @IdTarjeta IS NOT NULL AND @Ahora > @Hasta
        UPDATE hab.TarjetaHabitacion SET Estado = 'EXPIRADA' WHERE IdTarjeta = @IdTarjeta AND Estado = 'ACTIVA';
    INSERT hab.AccesoHabitacion(IdTarjeta, IdHabitacion, Medio, Permitido, Motivo)
    VALUES (@IdTarjeta, @IdHabitacion, @Medio, IIF(@Motivo IS NULL, 1, 0), @Motivo);
    SELECT CAST(IIF(@Motivo IS NULL, 1, 0) AS BIT) AS Permitido, ISNULL(@Motivo, 'Acceso concedido') AS Mensaje;
END
GO

-- 16. PROCEDIMIENTOS — FACTURACIÓN ELECTRÓNICA

/* Consecutivo (20) = sucursal(3) + terminal(5) + tipo de comprobante(2) + número(10)
   Clave (50)       = 506 + ddMMyy + identificación del emisor(12) + consecutivo(20) + situación(1) + código de seguridad(8)
   El UPDATE bloquea la fila del consecutivo hasta el fin de la transacción: no hay huecos ni números repetidos. */
CREATE PROCEDURE fac.sp_ReservarNumeracion @TipoDocumento VARCHAR(2), @Fecha DATETIME2(0),
                                           @Consecutivo CHAR(20) OUTPUT, @Clave CHAR(50) OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF @@TRANCOUNT = 0 THROW 50175, N'La numeración de comprobantes debe reservarse dentro de una transacción.', 1;
    DECLARE @n BIGINT;
    UPDATE fac.ConsecutivoDocumento SET @n = Ultimo = Ultimo + 1 WHERE TipoDocumento = @TipoDocumento;
    IF @n IS NULL THROW 50176, N'El tipo de comprobante no tiene consecutivo configurado.', 1;
    SET @Consecutivo = CONCAT(RIGHT(CONCAT('000',   CAST(dbo.fn_Param('FE_SUCURSAL') AS INT)), 3),
                              RIGHT(CONCAT('00000', CAST(dbo.fn_Param('FE_TERMINAL') AS INT)), 5),
                              CASE @TipoDocumento WHEN 'FE' THEN '01' WHEN 'NC' THEN '03' WHEN 'TE' THEN '04' END,
                              RIGHT(CONCAT('0000000000', @n), 10));
    SET @Clave = CONCAT('506', FORMAT(@Fecha, 'ddMMyy'),
                        RIGHT(CONCAT('000000000000', CAST(dbo.fn_Param('FE_IDENTIFICACION_EMISOR') AS BIGINT)), 12),
                        @Consecutivo, '1',                                              -- situación 1 = normal
                        RIGHT(CONCAT('00000000', ABS(CHECKSUM(NEWID())) % 100000000), 8));
END
GO
/* Emite un comprobante (FE, TE o NC) a partir de sus líneas. Lo usan los demás procedimientos, no el API.
   - FE si el receptor tiene cédula o DIMEX; TE si tiene pasaporte; NC si anula otro comprobante
   - Los montos del encabezado se calculan con las mismas fórmulas que las columnas de FacturaDetalle */
CREATE PROCEDURE fac.sp_EmitirComprobante
    @IdReserva INT, @TipoFactura VARCHAR(12), @Lineas fac.tp_LineaFactura READONLY, @IdUsuario INT,
    @IdFacturaReferencia INT, @RazonReferencia VARCHAR(180), @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @TipoDoc VARCHAR(2), @Cons CHAR(20), @Clave CHAR(50), @TipoIdRec VARCHAR(15);
    IF @@TRANCOUNT = 0 THROW 50175, N'La emisión de comprobantes debe hacerse dentro de una transacción.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Lineas) THROW 50172, N'Un comprobante necesita al menos una línea.', 1;
    SELECT @TipoIdRec = pe.TipoIdentificacion
    FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
    SET @TipoDoc = CASE WHEN @IdFacturaReferencia IS NOT NULL THEN 'NC'
                        WHEN @TipoIdRec IN ('CEDULA','DIMEX') THEN 'FE' ELSE 'TE' END;
    EXEC fac.sp_ReservarNumeracion @TipoDoc, @Ahora, @Cons OUTPUT, @Clave OUTPUT;

    INSERT fac.Factura(TipoDocumento, Consecutivo, Clave, CodigoActividad, IdReserva, IdCliente,
                       ReceptorNombre, ReceptorTipoId, ReceptorIdentificacion, ReceptorCorreo, TipoFactura,
                       IdFacturaReferencia, CodigoReferencia, RazonReferencia, FechaEmision,
                       Subtotal, Descuento, Impuesto, Total, EmitidaPor)
    SELECT @TipoDoc, @Cons, @Clave, RIGHT(CONCAT('000000', CAST(dbo.fn_Param('FE_CODIGO_ACTIVIDAD') AS INT)), 6),
           r.IdReserva, r.IdCliente,
           -- la nota de crédito conserva el receptor del comprobante que anula
           COALESCE(o.ReceptorNombre, CONCAT(pe.Nombre, ' ', pe.Apellidos)), COALESCE(o.ReceptorTipoId, pe.TipoIdentificacion),
           COALESCE(o.ReceptorIdentificacion, pe.Identificacion), COALESCE(o.ReceptorCorreo, pe.Correo), @TipoFactura,
           @IdFacturaReferencia, IIF(@IdFacturaReferencia IS NULL, NULL, '01'), @RazonReferencia, @Ahora,
           t.Sub, t.Des, t.Imp, t.Sub - t.Des + t.Imp, @IdUsuario
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    LEFT JOIN fac.Factura o ON o.IdFactura = @IdFacturaReferencia
    CROSS JOIN (SELECT SUM(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) AS Sub,
                       SUM(MontoDescuento) AS Des,
                       SUM(CAST(ROUND((CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento) * PorcentajeImpuesto / 100, 2)
                                AS DECIMAL(12,2))) AS Imp
                FROM @Lineas) t
    WHERE r.IdReserva = @IdReserva;
    SET @IdFactura = SCOPE_IDENTITY();

    INSERT fac.FacturaDetalle(IdFactura, NumeroLinea, TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
                              IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto,
                              IdReservaHabitacion, IdPedido)
    SELECT @IdFactura, ROW_NUMBER() OVER (ORDER BY Orden), TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
           IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto, IdReservaHabitacion, IdPedido
    FROM @Lineas;
END
GO
-- Penalización ya cobrada con lo pagado (cancelación o no-show): se emite y queda PAGADA
CREATE PROCEDURE fac.sp_FacturarPenalizacion @IdReserva INT, @Monto DECIMAL(12,2), @Descripcion VARCHAR(200),
                                             @IdUsuario INT, @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @L fac.tp_LineaFactura;
    INSERT @L(TipoLinea, Descripcion, Cantidad, PrecioUnitario) VALUES ('PENALIZACION', @Descripcion, 1, @Monto);
    EXEC fac.sp_EmitirComprobante @IdReserva, 'PENALIZACION', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
    UPDATE fac.Factura SET Estado = 'PAGADA' WHERE IdFactura = @IdFactura AND Estado = 'EMITIDA';
END
GO
/* Factura de la estadía con detalle para Hacienda:
   - Hospedaje: una línea por habitación y tramo de tarifa (temporada alta, baja o regular)
   - Servicio a la habitación: una línea por producto (13% IVA) + una línea de cargo por servicio (sin IVA)
   - El descuento de la reservación se aplica POR LÍNEA según a qué aplica; si es un monto fijo se prorratea */
CREATE PROCEDURE fac.sp_GenerarFacturaEstadia @IdReserva INT, @IdUsuario INT = NULL, @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    DECLARE @L fac.tp_LineaFactura;
    DECLARE @Eleg TABLE (Orden INT PRIMARY KEY, Bruto DECIMAL(12,2));
    DECLARE @IVA DECIMAL(5,2) = dbo.fn_Param('PCT_IVA'), @PctServ DECIMAL(5,2) = dbo.fn_Param('PCT_SERVICIO'),
            @IdDesc INT, @TipoDesc VARCHAR(10), @ValorDesc DECIMAL(12,2), @AplicaA VARCHAR(19), @NomDesc VARCHAR(80),
            @Base DECIMAL(12,2), @Fijo DECIMAL(12,2);
    BEGIN TRY
        IF @tc = 0 BEGIN TRAN;
        IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND Estado IN ('CHECKIN','CHECKOUT'))
            THROW 50060, N'Solo se factura una estadía en curso o finalizada.', 1;
        IF EXISTS (SELECT 1 FROM fac.Factura WHERE IdReserva = @IdReserva AND Estado <> 'ANULADA' AND TipoDocumento <> 'NC')
            THROW 50061, N'La reservación ya tiene un comprobante vigente. Anúlelo antes de emitir otro.', 1;

        -- Hospedaje y personas extra: tramos continuos de noches con el mismo precio pactado
        WITH n AS (
            SELECT lin.IdReservaHabitacion, h.Codigo, t.CodigoCabys, lin.PersonasExtra,
                   x.Fecha, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra,
                   DATEDIFF(DAY, '20000101', x.Fecha)
                   - ROW_NUMBER() OVER (PARTITION BY lin.IdReservaHabitacion, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra
                                        ORDER BY x.Fecha) AS Tramo
            FROM res.ReservaHabitacion lin
            JOIN hab.Habitacion h     ON h.IdHabitacion = lin.IdHabitacion
            JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            JOIN res.ReservaHabitacionNoche x ON x.IdReservaHabitacion = lin.IdReservaHabitacion
                                             AND x.Fecha >= lin.FechaDesde AND x.Fecha < lin.FechaHasta
            WHERE lin.IdReserva = @IdReserva AND lin.Estado <> 'CANCELADA'
        ), g AS (
            SELECT IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra,
                   MIN(Fecha) AS Desde, DATEADD(DAY, 1, MAX(Fecha)) AS Hasta, COUNT(*) AS Noches
            FROM n
            GROUP BY IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra, Tramo
        )
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdReservaHabitacion)
        SELECT z.TipoLinea, z.CodigoCabys, z.Descripcion, z.Cantidad, z.PrecioUnitario, @IVA, z.IdReservaHabitacion
        FROM (SELECT 1 AS Ord, g.IdReservaHabitacion, g.Desde, 'HOSPEDAJE' AS TipoLinea, g.CodigoCabys,
                     CONCAT('Hospedaje hab. ', g.Codigo, ISNULL(' - ' + tm.Nombre, ''), ' (', CONVERT(CHAR(10), g.Desde, 103),
                            ' - ', CONVERT(CHAR(10), g.Hasta, 103), ')') AS Descripcion,
                     CAST(g.Noches AS DECIMAL(10,2)) AS Cantidad, g.PrecioNoche AS PrecioUnitario
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              UNION ALL
              SELECT 2, g.IdReservaHabitacion, g.Desde, 'PERSONA_EXTRA', g.CodigoCabys,
                     CONCAT('Persona(s) extra hab. ', g.Codigo, ': ', g.PersonasExtra, ' x ', g.Noches, ' noche(s)',
                            ISNULL(' - ' + tm.Nombre, '')),
                     CAST(g.Noches * g.PersonasExtra AS DECIMAL(10,2)), g.PrecioPersonaExtra
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              WHERE g.PersonasExtra > 0 AND g.PrecioPersonaExtra > 0) z
        ORDER BY z.IdReservaHabitacion, z.Desde, z.Ord;

        -- Servicio a la habitación
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdPedido)
        SELECT s.TipoLinea, s.CodigoCabys, s.Descripcion, s.Cantidad, s.PrecioUnitario, s.PctImp, s.IdPedido
        FROM (SELECT p.IdPedido, 1 AS Ord, pd.IdPedidoDetalle AS Sub, 'SERVICIO_HABITACION' AS TipoLinea, pm.CodigoCabys,
                     LEFT(CONCAT('Pedido #', p.IdPedido, ': ', CAST(pm.Nombre AS VARCHAR(80))), 200) AS Descripcion,
                     CAST(pd.Cantidad AS DECIMAL(10,2)) AS Cantidad, pd.PrecioUnitario, @IVA AS PctImp
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              JOIN coc.PedidoDetalle pd ON pd.IdPedido = p.IdPedido
              JOIN coc.ProductoMenu pm  ON pm.IdProducto = pd.IdProducto
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0
              UNION ALL
              SELECT p.IdPedido, 2, 0, 'CARGO_SERVICIO', NULL,
                     CONCAT('Cargo por servicio ', @PctServ, '% - pedido #', p.IdPedido), 1, p.CargoServicio, 0
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0 AND p.CargoServicio > 0) s
        ORDER BY s.IdPedido, s.Ord, s.Sub;

        -- Descuento por línea
        SELECT @IdDesc = d.IdDescuento, @TipoDesc = d.Tipo, @ValorDesc = d.Valor, @AplicaA = d.AplicaA, @NomDesc = d.Nombre
        FROM res.Reserva r JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
        IF @IdDesc IS NOT NULL
        BEGIN
            INSERT @Eleg(Orden, Bruto)
            SELECT Orden, CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) FROM @L
            WHERE CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) > 0
              AND (   (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA') AND @AplicaA IN ('HOSPEDAJE','TODO'))
                   OR (TipoLinea = 'SERVICIO_HABITACION'         AND @AplicaA IN ('SERVICIO_HABITACION','TODO')));
            IF @TipoDesc = 'PORCENTAJE'
                UPDATE l SET IdDescuento = @IdDesc, PorcentajeDescuento = @ValorDesc,
                             MontoDescuento = ROUND(e.Bruto * @ValorDesc / 100, 2), NaturalezaDescuento = @NomDesc
                FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
            ELSE
            BEGIN
                SELECT @Base = ISNULL(SUM(Bruto), 0) FROM @Eleg;
                SET @Fijo = IIF(@ValorDesc > @Base, @Base, @ValorDesc);
                IF @Base > 0
                BEGIN
                    UPDATE l SET IdDescuento = @IdDesc, MontoDescuento = ROUND(@Fijo * e.Bruto / @Base, 2), NaturalezaDescuento = @NomDesc
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                    -- el residuo del redondeo va a la línea más grande
                    UPDATE @L SET MontoDescuento = MontoDescuento + (@Fijo - (SELECT SUM(MontoDescuento) FROM @L))
                    WHERE Orden = (SELECT TOP (1) Orden FROM @Eleg ORDER BY Bruto DESC, Orden);
                    UPDATE l SET PorcentajeDescuento = ROUND(l.MontoDescuento * 100 / e.Bruto, 2)
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                END
            END
        END

        EXEC fac.sp_EmitirComprobante @IdReserva, 'ESTADIA', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
        UPDATE coc.Pedido SET Facturado = 1 WHERE IdPedido IN (SELECT IdPedido FROM @L WHERE IdPedido IS NOT NULL);
        UPDATE f SET Estado = 'PAGADA' FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva
        WHERE f.IdFactura = @IdFactura AND r.MontoPagado >= f.Total;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT f.ReceptorCorreo, CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', N'Tiquete electrónico '), f.Consecutivo),
               CONCAT(N'Gracias por su estadía. Total facturado: ', FORMAT(f.Total, 'N2'), N'. Clave: ', f.Clave, N'. Puede verla en la app.'),
               'FACTURA_EMITIDA', f.IdFactura
        FROM fac.Factura f WHERE f.IdFactura = @IdFactura;
        IF @tc = 0 COMMIT;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO
-- Salida anticipada: se cobran solo las noches usadas (mínimo 1)
CREATE PROCEDURE hab.sp_CheckOut @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'E';
    DECLARE @Estado VARCHAR(12), @Entrada DATE, @Salida DATE, @Corte DATE, @IdCliente INT, @IdFactura INT,
            @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @Entrada = FechaEntrada, @Salida = FechaSalida, @IdCliente = IdCliente
        FROM res.Reserva WITH (UPDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL OR @Estado <> 'CHECKIN' THROW 50050, N'Solo se hace check-out de una reservación con check-in.', 1;
        IF EXISTS (SELECT 1 FROM coc.Pedido p JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
                   WHERE lin.IdReserva = @IdReserva AND p.Estado NOT IN ('ENTREGADO','CANCELADO'))
            THROW 50051, N'Hay pedidos de servicio a la habitación sin entregar.', 1;

        SET @Corte = IIF(@Hoy < @Salida, @Hoy, @Salida);
        IF @Corte <= @Entrada SET @Corte = DATEADD(DAY, 1, @Entrada);
        IF @Corte < @Salida
        BEGIN
            UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA' AND FechaDesde >= @Corte;
            UPDATE res.ReservaHabitacion SET FechaHasta = @Corte WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA' AND FechaHasta > @Corte;
            UPDATE res.Reserva SET FechaSalida = @Corte WHERE IdReserva = @IdReserva;
        END
        UPDATE res.ReservaHabitacion SET Estado = 'FINALIZADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        EXEC res.sp_RecalcularReserva @IdReserva;
        EXEC fac.sp_GenerarFacturaEstadia @IdReserva, @IdUsuario, @IdFactura OUTPUT;

        UPDATE res.Reserva SET Estado = 'CHECKOUT', FechaModificacion = SYSDATETIME() WHERE IdReserva = @IdReserva;
        UPDATE h SET Estado = 'LIMPIEZA' FROM hab.Habitacion h
        WHERE h.Estado = 'OCUPADA' AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
                                              WHERE lin.IdReserva = @IdReserva AND lin.IdHabitacion = h.IdHabitacion AND lin.Estado = 'FINALIZADA');
        UPDATE t SET Estado = 'EXPIRADA', FechaRevocacion = SYSDATETIME()
        FROM hab.TarjetaHabitacion t JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
        WHERE lin.IdReserva = @IdReserva AND t.Estado = 'ACTIVA';
        UPDATE res.Cliente
        SET EstadiasCompletadas = EstadiasCompletadas + 1,
            EsFrecuente = IIF(EstadiasCompletadas + 1 >= dbo.fn_Param('ESTADIAS_CLIENTE_FRECUENTE'), 1, EsFrecuente)
        WHERE IdCliente = @IdCliente;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT f.IdFactura, f.TipoDocumento, f.Consecutivo, f.Clave, f.Subtotal, f.Descuento, f.Impuesto, f.Total, f.Estado, r.MontoPagado,
           IIF(f.Total > r.MontoPagado, f.Total - r.MontoPagado, 0) AS SaldoPorCobrar,
           IIF(r.MontoPagado > f.Total, r.MontoPagado - f.Total, 0) AS SaldoAFavorCliente
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva WHERE f.IdFactura = @IdFactura;
END
GO
-- Anulación = nota de crédito por el total que referencia al comprobante original
CREATE PROCEDURE fac.sp_AnularFactura @IdFactura INT, @Motivo VARCHAR(180), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    DECLARE @IdReserva INT, @TipoFactura VARCHAR(12), @Estado VARCHAR(10), @TipoDoc VARCHAR(2), @IdNC INT;
    DECLARE @L fac.tp_LineaFactura;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdReserva = IdReserva, @TipoFactura = TipoFactura, @Estado = Estado, @TipoDoc = TipoDocumento
        FROM fac.Factura WITH (UPDLOCK, HOLDLOCK) WHERE IdFactura = @IdFactura;
        IF @Estado IS NULL OR @Estado = 'ANULADA' THROW 50062, N'La factura no existe o ya está anulada.', 1;
        IF @TipoDoc = 'NC' THROW 50171, N'Una nota de crédito no se anula.', 1;

        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario, IdDescuento, PorcentajeDescuento,
                  MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto, IdReservaHabitacion, IdPedido)
        SELECT TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario, IdDescuento, PorcentajeDescuento,
               MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto, IdReservaHabitacion, IdPedido
        FROM fac.FacturaDetalle WHERE IdFactura = @IdFactura ORDER BY NumeroLinea;
        EXEC fac.sp_EmitirComprobante @IdReserva, @TipoFactura, @L, @IdUsuario, @IdFactura, @Motivo, @IdNC OUTPUT;

        UPDATE fac.Factura SET Estado = 'ANULADA', MotivoAnulacion = @Motivo, FechaAnulacion = SYSDATETIME(), AnuladaPor = @IdUsuario
        WHERE IdFactura = @IdFactura;     -- el trigger libera los pedidos y encola el correo al cliente
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT IdFactura AS IdNotaCredito, Consecutivo, Clave, Total FROM fac.Factura WHERE IdFactura = @IdNC;
END
GO
-- Lo usa el servicio del backend que firma y envía los comprobantes a Hacienda
CREATE PROCEDURE fac.sp_RegistrarEstadoHacienda
    @IdFactura INT, @EstadoHacienda VARCHAR(10), @XmlComprobante VARBINARY(MAX) = NULL, @XmlRespuesta VARBINARY(MAX) = NULL,
    @Mensaje VARCHAR(500) = NULL, @MedioPago CHAR(2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE fac.Factura
    SET EstadoHacienda         = @EstadoHacienda,
        XmlComprobante         = ISNULL(@XmlComprobante, XmlComprobante),
        MedioPago              = ISNULL(@MedioPago, MedioPago),
        XmlRespuesta           = ISNULL(@XmlRespuesta, XmlRespuesta),
        MensajeHacienda        = ISNULL(@Mensaje, MensajeHacienda),
        FechaEnvioHacienda     = IIF(@EstadoHacienda = 'ENVIADA', SYSDATETIME(), FechaEnvioHacienda),
        FechaRespuestaHacienda = IIF(@EstadoHacienda IN ('ACEPTADA','RECHAZADA'), SYSDATETIME(), FechaRespuestaHacienda)
    WHERE IdFactura = @IdFactura;
    IF @@ROWCOUNT = 0 THROW 50177, N'El comprobante no existe.', 1;
END
GO

-- 17. PROCEDIMIENTOS — COCINA
-- @Items (JSON): [{"IdProducto":3,"Cantidad":2}, ...]
CREATE PROCEDURE coc.sp_CrearPedido @IdReservaHabitacion INT, @Items VARCHAR(MAX), @Notas VARCHAR(300) = NULL,
                                    @IdClienteSolicitante INT = NULL, @IdPedido INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Det TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL);
    DECLARE @IdHab INT, @IdCliente INT, @EstadoRes VARCHAR(12), @EstadoLin VARCHAR(10), @MinPrep INT, @Cola INT;
    IF ISNULL(ISJSON(@Items), 0) = 0 THROW 50070, N'Detalle del pedido inválido.', 1;
    INSERT @Det(IdProducto, Cantidad)
    SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Items) WITH (IdProducto INT, Cantidad INT)
    WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
    IF NOT EXISTS (SELECT 1 FROM @Det) OR EXISTS (SELECT 1 FROM @Det WHERE Cantidad NOT BETWEEN 1 AND 50)
        THROW 50071, N'Cantidades inválidas (1 a 50 por producto).', 1;
    SELECT @IdHab = lin.IdHabitacion, @IdCliente = r.IdCliente, @EstadoRes = r.Estado, @EstadoLin = lin.Estado
    FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
    IF @IdHab IS NULL OR @EstadoRes <> 'CHECKIN' OR @EstadoLin <> 'ACTIVA'
        THROW 50072, N'Solo se puede pedir servicio a la habitación durante una estadía activa.', 1;
    IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        -- Verificación en tiempo real: bloquea los productos para que dos pedidos no se lleven la última unidad
        IF EXISTS (SELECT 1 FROM @Det d LEFT JOIN coc.ProductoMenu p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = d.IdProducto
                   WHERE p.IdProducto IS NULL OR p.Disponible = 0 OR (p.Stock IS NOT NULL AND p.Stock < d.Cantidad))
            THROW 50073, N'Uno o más productos no están disponibles o no hay existencias suficientes.', 1;
        SELECT @MinPrep = MAX(p.MinutosPreparacion) FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        SELECT @Cola = COUNT(*) FROM coc.Pedido WHERE Estado IN ('CONFIRMADO','EN_PREPARACION');
        INSERT coc.Pedido(IdReservaHabitacion, IdHabitacion, Notas, MinPreparacionEst, MinEmpaqueEst, MinEntregaEst)
        VALUES (@IdReservaHabitacion, @IdHab, @Notas,
                @MinPrep + @Cola * CAST(dbo.fn_Param('MIN_POR_PEDIDO_EN_COLA') AS INT),
                CAST(dbo.fn_Param('MIN_EMPAQUE') AS INT), CAST(dbo.fn_Param('MIN_ENTREGA') AS INT));
        SET @IdPedido = SCOPE_IDENTITY();
        INSERT coc.PedidoDetalle(IdPedido, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdPedido, d.IdProducto, d.Cantidad, p.Precio FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido = @IdPedido;
END
GO
-- Cocina: CONFIRMADO, EN_PREPARACION, EMPAQUETADO  |  Meseros: EN_CAMINO, ENTREGADO
CREATE PROCEDURE coc.sp_CambiarEstadoPedido @IdPedido INT, @EstadoNuevo VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @EstadoNuevo = 'CANCELADO' THROW 50080, N'Para cancelar use coc.sp_CancelarPedido.', 1;
    DECLARE @Modulo VARCHAR(30) = IIF(@EstadoNuevo IN ('EN_CAMINO','ENTREGADO'), 'SERVICIO_HABITACION', 'COCINA'), @Actual VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, @Modulo, 'E';
    SELECT @Actual = Estado FROM coc.Pedido WHERE IdPedido = @IdPedido;
    IF @Actual IS NULL THROW 50081, N'El pedido no existe.', 1;
    UPDATE coc.Pedido
    SET Estado           = @EstadoNuevo,
        FechaConfirmado  = IIF(@EstadoNuevo = 'CONFIRMADO',     SYSDATETIME(), FechaConfirmado),
        FechaPreparacion = IIF(@EstadoNuevo = 'EN_PREPARACION', SYSDATETIME(), FechaPreparacion),
        FechaEmpaquetado = IIF(@EstadoNuevo = 'EMPAQUETADO',    SYSDATETIME(), FechaEmpaquetado),
        FechaEnCamino    = IIF(@EstadoNuevo = 'EN_CAMINO',      SYSDATETIME(), FechaEnCamino),
        FechaEntregado   = IIF(@EstadoNuevo = 'ENTREGADO',      SYSDATETIME(), FechaEntregado),
        IdUsuarioCocina  = IIF(@Modulo = 'COCINA', @IdUsuario, IdUsuarioCocina),
        IdUsuarioEntrega = IIF(@Modulo = 'SERVICIO_HABITACION', @IdUsuario, IdUsuarioEntrega)
    WHERE IdPedido = @IdPedido AND Estado = @Actual;          -- concurrencia: si otro lo cambió, no se pisa
    IF @@ROWCOUNT = 0 THROW 50082, N'Otro usuario cambió el pedido al mismo tiempo. Actualice la pantalla.', 1;
    SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido = @IdPedido;
END
GO
CREATE PROCEDURE coc.sp_CancelarPedido @IdPedido INT, @Motivo VARCHAR(200), @IdClienteSolicitante INT = NULL, @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'A';
    DECLARE @Estado VARCHAR(15), @IdCliente INT;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = p.Estado, @IdCliente = r.IdCliente
        FROM coc.Pedido p WITH (UPDLOCK, HOLDLOCK)
        JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        WHERE p.IdPedido = @IdPedido;
        IF @Estado IS NULL THROW 50081, N'El pedido no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADO')
            THROW 50083, N'El pedido ya está en preparación: la cancelación está bloqueada.', 1;
        UPDATE coc.Pedido SET Estado = 'CANCELADO', FechaCancelado = SYSDATETIME(), MotivoCancelacion = @Motivo
        WHERE IdPedido = @IdPedido;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO

-- 18. PROCEDIMIENTOS — EMPLEADOS Y PLANILLA

/* Registra al empleado sobre su Persona (si ya era cliente, se reutiliza la misma persona).
   Arranque: mientras no exista un ADMIN activo se permite registrar al primer empleado (el administrador). */
CREATE PROCEDURE rh.sp_RegistrarEmpleado
    @TipoIdentificacion VARCHAR(15), @Identificacion VARCHAR(30), @Nombre VARCHAR(60), @Apellidos VARCHAR(100),
    @Correo VARCHAR(150), @Telefono VARCHAR(20) = NULL, @IdPuesto INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2),
    @CuentaIBAN VARCHAR(22) = NULL, @FechaIngreso DATE, @IdUsuarioAdmin INT = NULL, @IdEmpleado INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
               JOIN seg.Usuario u ON u.IdUsuario = ur.IdUsuario WHERE r.Codigo = 'ADMIN' AND u.Activo = 1)
        EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'PLANILLA', 'C';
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
CREATE PROCEDURE rh.sp_GenerarPlanilla @TipoPeriodo VARCHAR(10), @FechaInicio DATE, @FechaFin DATE, @FechaPago DATE,
                                       @IdUsuario INT, @IdPlanilla INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'C';
    IF (@TipoPeriodo = 'QUINCENAL' AND DATEDIFF(DAY, @FechaInicio, @FechaFin) NOT BETWEEN 12 AND 16)
    OR (@TipoPeriodo = 'MENSUAL'   AND DATEDIFF(DAY, @FechaInicio, @FechaFin) NOT BETWEEN 27 AND 31)
        THROW 50125, N'El rango de fechas no corresponde al tipo de periodo.', 1;
    DECLARE @PctCCSS DECIMAL(5,2) = dbo.fn_Param('PCT_CCSS_OBRERO'),
            @Factor  DECIMAL(5,2) = IIF(@TipoPeriodo = 'QUINCENAL', 0.5, 1),
            @FactorExtra DECIMAL(5,2) = dbo.fn_Param('FACTOR_HORA_EXTRA'),
            @HorasMes    DECIMAL(6,2) = dbo.fn_Param('HORAS_MES_SALARIO');
    IF ISNULL(@HorasMes, 0) <= 0 OR ISNULL(@FactorExtra, 0) <= 0
        THROW 50129, N'Revise los parámetros HORAS_MES_SALARIO y FACTOR_HORA_EXTRA: deben ser mayores que cero.', 1;
    BEGIN TRY
        BEGIN TRAN;
        INSERT rh.Planilla(TipoPeriodo, FechaInicio, FechaFin, FechaPago, CreadaPor)
        VALUES (@TipoPeriodo, @FechaInicio, @FechaFin, @FechaPago, @IdUsuario);
        SET @IdPlanilla = SCOPE_IDENTITY();
        -- Mensual: salario × factor del periodo | Por hora: horas aprobadas × tarifa
        -- Extras: FACTOR_HORA_EXTRA × valor de la hora (hora mensual = salario / HORAS_MES_SALARIO)
        INSERT rh.PlanillaDetalle(IdPlanilla, IdEmpleado, SalarioBase, HorasOrdinarias, HorasExtra, MontoHorasExtra, PorcentajeCCSS)
        SELECT @IdPlanilla, e.IdEmpleado,
               CAST(IIF(e.TipoSalario = 'MENSUAL', e.MontoSalario * @Factor, ISNULL(hh.Ord, 0) * e.MontoSalario) AS DECIMAL(12,2)),
               ISNULL(hh.Ord, 0), ISNULL(hh.Ext, 0),
               CAST(ROUND(ISNULL(hh.Ext, 0) * IIF(e.TipoSalario = 'MENSUAL', e.MontoSalario / @HorasMes, e.MontoSalario) * @FactorExtra, 2) AS DECIMAL(12,2)),
               @PctCCSS
        FROM rh.Empleado e
        OUTER APPLY (SELECT SUM(r.HorasOrdinarias) AS Ord, SUM(r.HorasExtra) AS Ext FROM rh.RegistroHoras r
                     WHERE r.IdEmpleado = e.IdEmpleado AND r.Aprobado = 1 AND r.Fecha BETWEEN @FechaInicio AND @FechaFin) hh
        WHERE e.Activo = 1 AND e.FechaIngreso <= @FechaFin AND (e.FechaSalida IS NULL OR e.FechaSalida >= @FechaInicio);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT pd.IdPlanillaDetalle, CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Empleado, pu.Nombre AS Puesto,
           pd.SalarioBase, pd.MontoHorasExtra, pd.Bonificaciones, pd.SalarioBruto, pd.DeduccionCCSS, pd.ImpuestoRenta, pd.SalarioNeto
    FROM rh.PlanillaDetalle pd
    JOIN rh.Empleado e    ON e.IdEmpleado = pd.IdEmpleado
    JOIN dbo.Persona pe   ON pe.IdPersona = e.IdEmpleado
    JOIN rh.Puesto pu     ON pu.IdPuesto = e.IdPuesto
    WHERE pd.IdPlanilla = @IdPlanilla;
END
GO
CREATE PROCEDURE rh.sp_AprobarPlanilla @IdPlanilla INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'A';
    IF EXISTS (SELECT 1 FROM rh.Planilla WHERE IdPlanilla = @IdPlanilla AND CreadaPor = @IdUsuario)
        THROW 50126, N'Quien genera la planilla no puede aprobarla.', 1;
    UPDATE rh.Planilla SET Estado = 'APROBADA', AprobadaPor = @IdUsuario, FechaAprobacion = SYSDATETIME()
    WHERE IdPlanilla = @IdPlanilla AND Estado = 'BORRADOR';
    IF @@ROWCOUNT = 0 THROW 50127, N'La planilla no existe o no está en borrador.', 1;
END
GO
CREATE PROCEDURE rh.sp_PagarPlanilla @IdPlanilla INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'E';
    UPDATE rh.Planilla SET Estado = 'PAGADA' WHERE IdPlanilla = @IdPlanilla AND Estado = 'APROBADA';
    IF @@ROWCOUNT = 0 THROW 50128, N'La planilla debe estar APROBADA para pagarse.', 1;
END
GO

-- 18b. PROCEDIMIENTOS DE APOYO AL API
/* rol_api no puede leer ni escribir seg.* y no tiene UPDATE sobre hab.Habitacion:
   todo lo que el API necesita de esas tablas pasa por aquí. */

-- Se consulta en cada petición autenticada: si el sello cambió o el usuario se desactivó, el JWT ya no sirve
CREATE PROCEDURE seg.sp_ObtenerEstadoSesion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SecurityStamp, Activo FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END
GO
-- Mismas columnas que sp_ObtenerUsuarioLogin, por Id (renovar sesión, "mi perfil")
CREATE PROCEDURE seg.sp_ObtenerUsuario @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Login VARCHAR(150) = (SELECT NombreUsuario FROM seg.Usuario WHERE IdUsuario = @IdUsuario);
    EXEC seg.sp_ObtenerUsuarioLogin @Login;      -- con NULL devuelve el conjunto vacío
END
GO
-- El propio usuario cambia su contraseña (el API ya verificó la actual). El trigger renueva el sello y revoca sesiones
CREATE PROCEDURE seg.sp_CambiarPassword @IdUsuario INT, @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seg.Usuario SET PasswordHash = @PasswordHash, DebeCambiarPassword = 0
    WHERE IdUsuario = @IdUsuario AND Activo = 1;
    IF @@ROWCOUNT = 0 THROW 50113, N'El usuario no existe o está inactivo.', 1;
END
GO
-- Contraseña temporal asignada por un administrador: debe cambiarla al entrar
CREATE PROCEDURE seg.sp_ExigirCambioPassword @IdUsuarioAdmin INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'C';
    UPDATE seg.Usuario SET DebeCambiarPassword = 1 WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N'El usuario no existe o está inactivo.', 1;
END
GO
-- Desactivar dispara trg_Usuario_Seguridad: renueva el sello y revoca sus sesiones
CREATE PROCEDURE seg.sp_CambiarEstadoUsuario @IdUsuarioAdmin INT, @IdUsuario INT, @Activo BIT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'E';
    IF @IdUsuarioAdmin = @IdUsuario AND @Activo = 0 THROW 50109, N'Un usuario no puede desactivarse a sí mismo.', 1;
    UPDATE seg.Usuario SET Activo = @Activo WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N'El usuario no existe o está inactivo.', 1;
END
GO
-- Arranque: ¿ya existe un administrador activo? (misma condición que sp_CrearUsuario)
CREATE PROCEDURE seg.sp_HayAdministrador
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                            JOIN seg.Usuario u ON u.IdUsuario = ur.IdUsuario
                            WHERE r.Codigo = 'ADMIN' AND u.Activo = 1), 1, 0) AS BIT) AS HayAdministrador;
END
GO
-- sp_AsignarRol no avisa si el código no existe: el API lo consulta antes
CREATE PROCEDURE seg.sp_ExisteRol @CodigoRol VARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.Rol WHERE Codigo = @CodigoRol AND Activo = 1), 1, 0) AS BIT) AS Existe;
END
GO
CREATE PROCEDURE seg.sp_ListarUsuarios @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'V';
    SELECT u.IdUsuario, u.NombreUsuario, CONCAT(p.Nombre, ' ', p.Apellidos) AS NombreCompleto, p.Correo, u.Activo,
           u.DebeCambiarPassword, u.BloqueadoHasta, u.UltimoAcceso,
           (SELECT STRING_AGG(r.Codigo, ',') WITHIN GROUP (ORDER BY r.Codigo)
            FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE ur.IdUsuario = u.IdUsuario) AS Roles
    FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    ORDER BY u.NombreUsuario;
END
GO
-- Una fila por rol y módulo (los roles sin módulos salen una vez con Modulo NULL)
CREATE PROCEDURE seg.sp_ListarRoles @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, 'SEGURIDAD', 'V';
    SELECT r.Codigo, r.Nombre, r.Ambito, r.Activo, m.Codigo AS Modulo, m.Nombre AS NombreModulo,
           rm.PuedeVer, rm.PuedeCrear, rm.PuedeEditar, rm.PuedeAnular
    FROM seg.Rol r
    LEFT JOIN seg.RolModulo rm ON rm.IdRol = r.IdRol
    LEFT JOIN seg.Modulo m     ON m.IdModulo = rm.IdModulo
    ORDER BY r.Ambito, r.Nombre, m.Nombre;
END
GO
-- Cambiar el tipo cambia capacidad y tarifa: no se permite con reservaciones vigentes en la habitación
CREATE PROCEDURE hab.sp_CambiarTipoHabitacion @IdHabitacion INT, @IdTipoHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N'La habitación no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion AND Activo = 1)
        THROW 50143, N'El tipo de habitación no existe o está inactivo.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- que nadie reserve la habitación mientras cambia
        IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA'
                     AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50142, N'La habitación tiene reservaciones vigentes: reubíquelas antes de cambiar su tipo.', 1;
        UPDATE hab.Habitacion SET IdTipoHabitacion = @IdTipoHabitacion WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
CREATE PROCEDURE hab.sp_CambiarActivaHabitacion @IdHabitacion INT, @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'A';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N'La habitación no existe.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        IF @Activa = 0 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA'
                                     AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50145, N'La habitación tiene reservaciones vigentes: reubíquelas antes de desactivarla.', 1;
        UPDATE hab.Habitacion SET Activa = @Activa WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
/* Pago registrado por error: se anula (nunca se borra ni se edita) y trg_Pago_Procesar recalcula lo pagado y el plan de abonos.
   - No se tocan reservaciones cerradas (cancelada, expirada, no-show): su liquidación ya se hizo con esos pagos
   - Con un comprobante vigente primero se anula el comprobante (nota de crédito) y luego el pago
   - Si el pago anulado era el que cubría el anticipo, la reservación vuelve a PENDIENTE con un plazo nuevo para pagar */
CREATE PROCEDURE res.sp_AnularPago @IdPago INT, @Motivo VARCHAR(200), @IdUsuario INT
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
        IF @@ROWCOUNT > 0 EXEC res.sp_GenerarPlanAbonos @IdReserva;     -- el anticipo vence con el plazo nuevo
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
/* "Olvidé mi contraseña" (paso 1). El API genera un token aleatorio, arma el enlace y envía solo el SHA-256 del token.
   Nunca avisa si el usuario existe: con un login desconocido, inactivo o con demasiadas solicitudes no hace nada.
   El correo queda en dbo.ColaCorreo con el enlace; el servicio de correo debería vaciar el cuerpo después de enviarlo */
CREATE PROCEDURE seg.sp_SolicitarRecuperacion @Login VARCHAR(150), @TokenHash BINARY(32), @Enlace VARCHAR(400), @Ip VARCHAR(45) = NULL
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
        -- solo sirve el enlace más reciente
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
/* "Olvidé mi contraseña" (paso 2): el token se usa una sola vez. Cambiar el hash dispara trg_Usuario_Seguridad
   (sello nuevo y sesiones revocadas); además se levanta el bloqueo por intentos, porque la persona probó que es dueña del correo */
CREATE PROCEDURE seg.sp_RestablecerPassword @TokenHash BINARY(32), @PasswordHash VARCHAR(255)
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


-- 19. DATOS INICIALES

INSERT dbo.Parametro(Clave, Valor, Descripcion) VALUES
-- Reservas
('MIN_NOCHES_RESERVA',               1,    'Estadía mínima en noches'),
('DIAS_MAX_ANTICIPACION_RESERVA',  365,    'Con cuántos días de anticipación como máximo se puede reservar'),
('MIN_EXPIRA_PENDIENTE',            30,    'Minutos para pagar el anticipo antes de liberar la habitación'),
('SEG_ESPERA_DISPONIBILIDAD',       15,    'Segundos que una reserva espera a que termine otra simultánea antes de rechazarse'),
('HORA_CHECKIN',                    15,    'Hora de check-in (base del cálculo de cancelación)'),
('HORA_CHECKOUT',                   12,    'Hora de check-out (vencimiento de tarjetas)'),
('ESTADIAS_CLIENTE_FRECUENTE',       5,    'Estadías completadas para ser cliente frecuente'),
('PCT_DESC_PENALIZACION_FRECUENTE', 50,    '% de rebaja sobre la penalización por cancelar (cliente frecuente)'),
('PCT_PENALIZACION_NO_SHOW',       100,    '% de lo pagado que se retiene si el cliente no se presenta'),
-- Anticipo y abonos
('PCT_ANTICIPO',                    30,    '% del total que se cobra como anticipo para confirmar (primer abono)'),
('CANTIDAD_MAX_ABONOS',              3,    'Cantidad máxima de cuotas del plan de abonos (incluye el anticipo)'),
('PCT_ABONO_MINIMO',                20,    '% mínimo del total que debe tener cada abono (salvo el que cancela el saldo)'),
('DIAS_MIN_ENTRE_ABONOS',            1,    'Días mínimos de separación entre cuotas del plan de abonos'),
('DIAS_LIMITE_SALDO',                3,    'Días antes del check-in en que el saldo debe estar pagado'),
-- Impuestos y cargos
('PCT_IVA',                         13,    'IVA'),
('PCT_SERVICIO',                    10,    'Cargo por servicio en alimentos'),
-- Seguridad
('MAX_INTENTOS_LOGIN',               5,    'Intentos fallidos antes de bloquear la cuenta (app y web)'),
('MIN_BLOQUEO_LOGIN',               15,    'Minutos de bloqueo de la cuenta'),
('MAX_INTENTOS_IP',                 20,    'Intentos fallidos desde una misma IP que la marcan como bloqueada (fuerza bruta)'),
('MIN_VENTANA_INTENTOS_IP',         10,    'Minutos hacia atrás en que se cuentan los intentos fallidos por IP'),
('DIAS_VIGENCIA_REFRESH_TOKEN',      7,    'Días de vigencia de una sesión (refresh token)'),
('MIN_VIGENCIA_RECUPERACION',       30,    'Minutos de vigencia del enlace de "olvidé mi contraseña"'),
('MAX_RECUPERACIONES_HORA',          3,    'Enlaces de recuperación que un usuario puede pedir por hora'),
-- Cocina
('MIN_EMPAQUE',                      5,    'Minutos estimados de empaquetado'),
('MIN_ENTREGA',                     10,    'Minutos estimados de entrega a la habitación'),
('MIN_POR_PEDIDO_EN_COLA',           3,    'Minutos extra por cada pedido que la cocina tiene en curso'),
-- Planilla
('PCT_CCSS_OBRERO',              10.67,    'Cuota obrera CCSS (verificar el porcentaje vigente)'),
('FACTOR_HORA_EXTRA',              1.5,    'Multiplicador del valor de la hora extra'),
('HORAS_MES_SALARIO',              240,    'Horas del mes para sacar el valor de la hora de un salario mensual'),
-- Factura electrónica: VALORES DE EJEMPLO, reemplazar por los datos reales del hotel inscritos en Hacienda
('FE_IDENTIFICACION_EMISOR', 3101000000,   'Cédula jurídica del hotel (emisor de los comprobantes)'),
('FE_CODIGO_ACTIVIDAD',         551001,    'Código de actividad económica del hotel ante Hacienda'),
('FE_SUCURSAL',                      1,    'Número de sucursal para el consecutivo'),
('FE_TERMINAL',                      1,    'Número de terminal / punto de venta para el consecutivo');

INSERT dbo.TransicionEstado(Entidad, EstadoOrigen, EstadoDestino) VALUES
('RESERVA','PENDIENTE','CONFIRMADA'), ('RESERVA','PENDIENTE','CANCELADA'), ('RESERVA','PENDIENTE','EXPIRADA'),
('RESERVA','CONFIRMADA','CHECKIN'),   ('RESERVA','CONFIRMADA','CANCELADA'), ('RESERVA','CONFIRMADA','NO_SHOW'),
('RESERVA','CHECKIN','CHECKOUT'),
('RESERVA','CONFIRMADA','PENDIENTE'),   -- solo res.sp_AnularPago: se anuló el pago que cubría el anticipo
('PEDIDO','PENDIENTE','CONFIRMADO'),  ('PEDIDO','PENDIENTE','CANCELADO'),
('PEDIDO','CONFIRMADO','EN_PREPARACION'), ('PEDIDO','CONFIRMADO','CANCELADO'),
('PEDIDO','EN_PREPARACION','EMPAQUETADO'), ('PEDIDO','EMPAQUETADO','EN_CAMINO'), ('PEDIDO','EN_CAMINO','ENTREGADO'),
('FACTURA','EMITIDA','PAGADA'), ('FACTURA','EMITIDA','ANULADA'), ('FACTURA','PAGADA','ANULADA'),
('HACIENDA','PENDIENTE','ENVIADA'), ('HACIENDA','ENVIADA','ACEPTADA'), ('HACIENDA','ENVIADA','RECHAZADA'),
('PLANILLA','BORRADOR','APROBADA'), ('PLANILLA','BORRADOR','ANULADA'),
('PLANILLA','APROBADA','PAGADA'),   ('PLANILLA','APROBADA','ANULADA');

-- Módulos de la web de administración
INSERT seg.Modulo(Codigo, Nombre) VALUES
('SEGURIDAD', 'Usuarios y permisos'), ('RESERVAS', 'Reservaciones'), ('RECEPCION', 'Recepción / Check-in'),
('HABITACIONES', 'Habitaciones'), ('COCINA', 'Cocina'), ('SERVICIO_HABITACION', 'Servicio a la habitación'),
('FACTURACION', 'Facturación'), ('PLANILLA', 'Planilla'), ('REPORTES', 'Reportes');

INSERT seg.Rol(Codigo, Nombre, Ambito) VALUES
('ADMIN', 'Administrador', 'SISTEMA'), ('RECEPCIONISTA', 'Recepcionista', 'SISTEMA'), ('COCINERO', 'Cocinero', 'SISTEMA'),
('MESERO', 'Mesero', 'SISTEMA'), ('CONTADOR', 'Contador', 'SISTEMA'), ('CLIENTE', 'Cliente (app)', 'APP');

INSERT seg.RolModulo(IdRol, IdModulo, PuedeVer, PuedeCrear, PuedeEditar, PuedeAnular)
SELECT r.IdRol, m.IdModulo, 1, 1, 1, 1 FROM seg.Rol r CROSS JOIN seg.Modulo m WHERE r.Codigo = 'ADMIN'
UNION ALL
SELECT r.IdRol, m.IdModulo, v.Ver, v.Crear, v.Editar, v.Anular
FROM (VALUES ('RECEPCIONISTA','RESERVAS',1,1,1,1), ('RECEPCIONISTA','RECEPCION',1,1,1,0),
             ('RECEPCIONISTA','HABITACIONES',1,0,1,0), ('RECEPCIONISTA','FACTURACION',1,1,0,0),
             ('COCINERO','COCINA',1,1,1,1),
             ('MESERO','SERVICIO_HABITACION',1,0,1,0),
             ('CONTADOR','FACTURACION',1,1,1,1), ('CONTADOR','PLANILLA',1,1,1,1), ('CONTADOR','REPORTES',1,0,0,0)
     ) v(Rol, Modulo, Ver, Crear, Editar, Anular)
JOIN seg.Rol r ON r.Codigo = v.Rol
JOIN seg.Modulo m ON m.Codigo = v.Modulo;

-- Infraestructura: 4 edificios × 6 pisos × 10 habitaciones = 240
INSERT hab.Edificio(Numero, Codigo, Nombre) VALUES (1,'A','Edificio A'), (2,'B','Edificio B'), (3,'C','Edificio C'), (4,'D','Edificio D');
INSERT hab.Piso(IdEdificio, Numero)
SELECT e.IdEdificio, p.n FROM hab.Edificio e CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6)) p(n);

INSERT hab.TipoHabitacion(Nombre, CapacidadBase, CapacidadMaxima, CantidadCamas, TipoCama, MetrosCuadrados,
                          PrecioNoche, PrecioPersonaExtra, Descripcion) VALUES
(N'Sencilla', 1, 2, 1, 'INDIVIDUAL', 18,  35000, 10000, N'Cama individual'),
(N'Doble',    2, 3, 1, 'QUEEN',      24,  55000, 12000, N'Cama queen o dos individuales'),
(N'Familiar', 2, 4, 2, 'QUEEN',      32,  75000, 12000, N'Dos camas queen'),
(N'Suite',    2, 4, 1, 'KING',       45, 120000, 15000, N'Sala y jacuzzi');

INSERT hab.Habitacion(IdPiso, NumeroEnPiso, Codigo, IdTipoHabitacion)
SELECT pi.IdPiso, n.n, CONCAT(e.Codigo, '-', pi.Numero, RIGHT(CONCAT('0', n.n), 2)), t.IdTipoHabitacion
FROM hab.Piso pi
JOIN hab.Edificio e ON e.IdEdificio = pi.IdEdificio
CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10)) n(n)
JOIN hab.TipoHabitacion t ON t.Nombre = CASE WHEN pi.Numero <= 2 THEN N'Sencilla' WHEN pi.Numero <= 4 THEN N'Doble'
                                             WHEN pi.Numero = 5 THEN N'Familiar' ELSE N'Suite' END;

INSERT hab.Amenidad(Codigo, Nombre) VALUES
('WIFI', N'Wi-Fi'), ('AIRE_ACONDICIONADO', N'Aire acondicionado'), ('TV', N'Televisión'), ('CAJA_FUERTE', N'Caja fuerte'),
('MINIBAR', N'Minibar'), ('CAFETERA', N'Cafetera'), ('JACUZZI', N'Jacuzzi'), ('BALCON', N'Balcón'), ('SALA', N'Sala de estar');

INSERT hab.TipoHabitacionAmenidad(IdTipoHabitacion, IdAmenidad)
SELECT t.IdTipoHabitacion, a.IdAmenidad
FROM (VALUES (N'Sencilla','WIFI'), (N'Sencilla','AIRE_ACONDICIONADO'), (N'Sencilla','TV'),
             (N'Doble','WIFI'), (N'Doble','AIRE_ACONDICIONADO'), (N'Doble','TV'), (N'Doble','CAJA_FUERTE'),
             (N'Familiar','WIFI'), (N'Familiar','AIRE_ACONDICIONADO'), (N'Familiar','TV'), (N'Familiar','CAJA_FUERTE'), (N'Familiar','MINIBAR'),
             (N'Suite','WIFI'), (N'Suite','AIRE_ACONDICIONADO'), (N'Suite','TV'), (N'Suite','CAJA_FUERTE'), (N'Suite','MINIBAR'),
             (N'Suite','CAFETERA'), (N'Suite','JACUZZI'), (N'Suite','BALCON'), (N'Suite','SALA')) v(Tipo, Amenidad)
JOIN hab.TipoHabitacion t ON t.Nombre = v.Tipo
JOIN hab.Amenidad a       ON a.Codigo = v.Amenidad;

-- Temporadas de ejemplo (ajustar al calendario real del hotel)
INSERT hab.Temporada(Nombre, Tipo, FechaInicio, FechaFin, PorcentajeAjuste) VALUES
('Fin y principio de año 2026-2027', 'ALTA', '2026-12-15', '2027-01-15',  25),
('Semana Santa 2027',                'ALTA', '2027-03-21', '2027-03-28',  20),
('Temporada lluviosa 2027',          'BAJA', '2027-09-01', '2027-10-31', -15);

INSERT res.Descuento(Codigo, Nombre, Clase, Tipo, Valor, AplicaA, IdTemporada, MinNoches, UsosMaximos)
SELECT NULL, 'Cliente frecuente', 'CLIENTE_FRECUENTE', 'PORCENTAJE', 10, 'HOSPEDAJE', NULL, NULL, NULL
UNION ALL
SELECT 'LLUVIOSA3', 'Promoción temporada lluviosa (3+ noches)', 'PROMOCION', 'PORCENTAJE', 10, 'TODO', t.IdTemporada, 3, 100
FROM hab.Temporada t WHERE t.Nombre = 'Temporada lluviosa 2027';

INSERT fac.ConsecutivoDocumento(TipoDocumento, Ultimo) VALUES ('FE', 0), ('TE', 0), ('NC', 0);

INSERT res.PoliticaCancelacion(Nombre, HorasMinimas, PorcentajePenalizacion) VALUES
('72 horas o más antes',     72,   0),
('Entre 24 y 72 horas antes', 24,  50),
('Menos de 24 horas',          0, 100);

INSERT coc.CategoriaMenu(Nombre) VALUES (N'Desayunos'), (N'Platos fuertes'), (N'Bebidas'), (N'Postres');
INSERT coc.ProductoMenu(IdCategoria, Nombre, Precio, MinutosPreparacion, Stock)
SELECT c.IdCategoria, v.Nombre, v.Precio, v.Minutos, v.Stock
FROM (VALUES (N'Desayunos', N'Gallo pinto completo', 4500, 15, NULL),
             (N'Desayunos', N'Panqueques con frutas', 4000, 12, NULL),
             (N'Platos fuertes', N'Casado de pollo', 6500, 20, NULL),
             (N'Platos fuertes', N'Filete de res', 12500, 25, 30),
             (N'Bebidas', N'Jugo natural', 1800, 5, NULL),
             (N'Postres', N'Tres leches', 2800, 3, 20)) v(Categoria, Nombre, Precio, Minutos, Stock)
JOIN coc.CategoriaMenu c ON c.Nombre = v.Categoria;

INSERT rh.Puesto(Nombre, IdRol)
SELECT v.Nombre, r.IdRol
FROM (VALUES ('Administrador','ADMIN'), ('Recepcionista','RECEPCIONISTA'), ('Cocinero','COCINERO'),
             ('Mesero','MESERO'), ('Contador','CONTADOR'), ('Camarista',NULL), ('Mantenimiento',NULL)) v(Nombre, Rol)
LEFT JOIN seg.Rol r ON r.Codigo = v.Rol;
GO
/* Arranque del sistema (ejecutar desde el backend con el hash real):
   DECLARE @Id INT;
   EXEC rh.sp_RegistrarEmpleado 'CEDULA', '101110111', 'Nombre', 'Apellidos', 'admin@hotel.com', NULL,
        @IdPuesto = 1, @TipoSalario = 'MENSUAL', @MontoSalario = 1000000, @FechaIngreso = '2026-01-01', @IdEmpleado = @Id OUTPUT;
   EXEC seg.sp_CrearUsuario @IdPersona = @Id, @NombreUsuario = 'admin', @PasswordHash = '<hash BCrypt>',
        @CodigoRol = 'ADMIN', @IdUsuario = @Id OUTPUT;                                                            */


-- 20. SEGURIDAD DE LA BASE: el API NO toca tablas críticas directamente

CREATE ROLE rol_api;
GO
-- Escrituras críticas SOLO por procedimientos (que validan permisos y reglas)
GRANT EXECUTE ON SCHEMA::seg TO rol_api;
GRANT EXECUTE ON SCHEMA::res TO rol_api;
GRANT EXECUTE ON SCHEMA::hab TO rol_api;
GRANT EXECUTE ON SCHEMA::coc TO rol_api;
GRANT EXECUTE ON SCHEMA::fac TO rol_api;
GRANT EXECUTE ON SCHEMA::rh  TO rol_api;
GRANT EXECUTE ON dbo.fn_Param TO rol_api;
-- Procedimientos internos: solo los llaman otros procedimientos (el encadenamiento de propiedad los sigue permitiendo)
DENY EXECUTE ON res.sp_RecalcularReserva    TO rol_api;
DENY EXECUTE ON res.sp_GenerarNoches        TO rol_api;
DENY EXECUTE ON res.sp_GenerarPlanAbonos    TO rol_api;
DENY EXECUTE ON res.sp_BloquearDisponibilidad TO rol_api;
DENY EXECUTE ON fac.sp_ReservarNumeracion   TO rol_api;
DENY EXECUTE ON fac.sp_EmitirComprobante    TO rol_api;
DENY EXECUTE ON fac.sp_FacturarPenalizacion TO rol_api;
-- Lectura para consultas y pantallas
GRANT SELECT ON SCHEMA::res TO rol_api;
GRANT SELECT ON SCHEMA::hab TO rol_api;
GRANT SELECT ON SCHEMA::coc TO rol_api;
GRANT SELECT ON SCHEMA::fac TO rol_api;
GRANT SELECT ON SCHEMA::rh  TO rol_api;
GRANT SELECT ON dbo.Persona   TO rol_api;
GRANT SELECT ON dbo.Parametro TO rol_api;
GRANT SELECT, UPDATE ON dbo.ColaCorreo TO rol_api;          -- el servicio de correo marca ENVIADO/ERROR
-- CRUD directo solo en catálogos y datos de contacto
GRANT UPDATE ON dbo.Persona (Nombre, Apellidos, Correo, Telefono) TO rol_api;
GRANT UPDATE ON res.Cliente (Activo)          TO rol_api;
GRANT INSERT, UPDATE ON res.Huesped           TO rol_api;
GRANT INSERT, UPDATE ON res.Descuento         TO rol_api;
GRANT INSERT, UPDATE ON hab.TipoHabitacion    TO rol_api;
GRANT INSERT, UPDATE ON hab.Amenidad          TO rol_api;
GRANT INSERT, UPDATE ON hab.Temporada         TO rol_api;
GRANT INSERT, UPDATE ON hab.BloqueoHabitacion TO rol_api;
GRANT INSERT, UPDATE ON coc.CategoriaMenu     TO rol_api;
GRANT INSERT, UPDATE ON coc.ProductoMenu      TO rol_api;
GRANT INSERT, UPDATE ON rh.Puesto             TO rol_api;
GRANT UPDATE ON rh.Empleado (IdPuesto, TipoSalario, MontoSalario, CuentaIBAN, FechaSalida, Activo) TO rol_api;
GRANT INSERT, UPDATE ON rh.RegistroHoras      TO rol_api;
GRANT UPDATE ON rh.PlanillaDetalle (Bonificaciones, ImpuestoRenta, OtrasDeducciones) TO rol_api;
-- Prohibiciones explícitas
DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::seg TO rol_api;   -- usuarios/hash/tokens solo vía procedimientos
DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::aud TO rol_api;   -- la bitácora no la toca el API
DENY DELETE ON SCHEMA::res TO rol_api;
DENY DELETE ON SCHEMA::hab TO rol_api;
DENY DELETE ON SCHEMA::coc TO rol_api;
DENY DELETE ON SCHEMA::fac TO rol_api;
DENY DELETE ON SCHEMA::rh  TO rol_api;
DENY DELETE ON dbo.Persona TO rol_api;
DENY VIEW DEFINITION TO rol_api;                                 -- no puede leer el código de procedimientos/triggers
GO
/* Se va ejecutar UNA sola vez. La contraseña sale de un gestor de secretos o variable de entorno,
   NUNCA de un .txt, del repositorio ni del appsettings.json subido a Git:

CREATE LOGIN hotel_api WITH PASSWORD = N'<<CONTRASEÑA_LARGA_ALEATORIA>>', CHECK_POLICY = ON, DEFAULT_DATABASE = HotelDB;
CREATE USER hotel_api FOR LOGIN hotel_api;
ALTER ROLE rol_api ADD MEMBER hotel_api;
*/
-- El login vive en la instancia y sobrevive a recrear la base: si ya existe, se vuelve a crear su usuario aquí
IF SUSER_ID(N'hotel_api') IS NOT NULL AND USER_ID(N'hotel_api') IS NULL
BEGIN
    CREATE USER hotel_api FOR LOGIN hotel_api;
    ALTER ROLE rol_api ADD MEMBER hotel_api;
END
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/001_Habitaciones_Fotografias.sql
-- =====================================================================
-- Ejecutar manualmente sobre HotelDB. No modifica los objetos del script aprobado.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @Resultado INT;
    EXEC @Resultado = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones',
        @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
    IF @Resultado < 0 THROW 50900, N'No se pudo bloquear la actualización del esquema.', 1;
    IF OBJECT_ID(N'hab.Habitacion', N'U') IS NULL
        THROW 50901, N'Falta la base aprobada. Ejecute primero HotelDB_Proyecto.sql únicamente en una instalación nueva.', 1;

    IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL
        CREATE TABLE dbo.VersionEsquema (
            Version INT NOT NULL CONSTRAINT PK_VersionEsquema PRIMARY KEY,
            Nombre NVARCHAR(150) NOT NULL,
            FechaAplicacion DATETIME2(0) NOT NULL CONSTRAINT DF_VersionEsquema_Fecha DEFAULT SYSUTCDATETIME()
        );

    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 1)
    BEGIN
        -- Si un objeto con este nombre ya existe sin versión, exigir revisión, no asumir compatibilidad.
        IF OBJECT_ID(N'hab.HabitacionFoto', N'U') IS NOT NULL
            THROW 50902, N'HabitacionFoto ya existe sin versión registrada. Revise su compatibilidad antes de continuar.', 1;

        CREATE TABLE hab.HabitacionFoto (
            IdFoto INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_HabitacionFoto PRIMARY KEY,
            IdHabitacion INT NOT NULL,
            RutaArchivo VARCHAR(100) NOT NULL,
            EsPrincipal BIT NOT NULL CONSTRAINT DF_HabitacionFoto_Principal DEFAULT 0,
            OrdenVisualizacion INT NOT NULL CONSTRAINT DF_HabitacionFoto_Orden DEFAULT 0,
            FechaRegistro DATETIME2(0) NOT NULL CONSTRAINT DF_HabitacionFoto_Fecha DEFAULT SYSUTCDATETIME(),
            CONSTRAINT FK_HabitacionFoto_Habitacion FOREIGN KEY (IdHabitacion) REFERENCES hab.Habitacion(IdHabitacion),
            CONSTRAINT UQ_HabitacionFoto_Ruta UNIQUE (RutaArchivo),
            CONSTRAINT CK_HabitacionFoto_Orden CHECK (OrdenVisualizacion >= 0),
            CONSTRAINT CK_HabitacionFoto_Ruta CHECK (RutaArchivo NOT LIKE '%/%' AND RutaArchivo NOT LIKE '%\%' AND RutaArchivo NOT LIKE '%:%')
        );
        CREATE UNIQUE INDEX UX_HabitacionFoto_Principal ON hab.HabitacionFoto(IdHabitacion) WHERE EsPrincipal = 1;
        CREATE INDEX IX_HabitacionFoto_Orden ON hab.HabitacionFoto(IdHabitacion, OrdenVisualizacion, IdFoto);
        INSERT dbo.VersionEsquema(Version, Nombre) VALUES (1, N'Habitaciones: fotografías');
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/008_Integracion_Backend_Actualizado.sql
-- =====================================================================
-- Integración aditiva con los commits 0cbd573 y fa4d644.
-- No ejecutar 004/005 antiguas en una instalación nueva: esta actualización incorpora sus ampliaciones vigentes.
-- Precondición: respaldo verificado. Para una base nueva usar el SQL aprobado y luego 001 + 008.
USE HotelDB;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
BEGIN TRY
 BEGIN TRAN;
 DECLARE @bloqueo INT;
 EXEC @bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
 IF @bloqueo<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
 IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL OR OBJECT_ID('hab.HabitacionFoto','U') IS NULL
  THROW 50903,N'Aplique primero la actualización 001.',1;
 IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=8)
 BEGIN
  -- Solo campos ausentes de la versión local antigua; los datos desconocidos quedan NULL.
  IF COL_LENGTH('hab.TipoHabitacion','CantidadCamas') IS NULL ALTER TABLE hab.TipoHabitacion ADD CantidadCamas TINYINT NULL;
  IF COL_LENGTH('hab.TipoHabitacion','TipoCama') IS NULL ALTER TABLE hab.TipoHabitacion ADD TipoCama VARCHAR(12) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','MetrosCuadrados') IS NULL ALTER TABLE hab.TipoHabitacion ADD MetrosCuadrados DECIMAL(6,2) NULL;
  IF COL_LENGTH('hab.TipoHabitacion','CodigoCabys') IS NULL ALTER TABLE hab.TipoHabitacion ADD CodigoCabys CHAR(13) NULL;
  IF OBJECT_ID('hab.Amenidad','U') IS NULL CREATE TABLE hab.Amenidad(IdAmenidad INT IDENTITY PRIMARY KEY,Codigo VARCHAR(30) NOT NULL UNIQUE,Nombre NVARCHAR(60) NOT NULL,Descripcion NVARCHAR(200),Activa BIT NOT NULL DEFAULT 1);
  IF OBJECT_ID('hab.TipoHabitacionAmenidad','U') IS NULL CREATE TABLE hab.TipoHabitacionAmenidad(IdTipoHabitacionAmenidad INT IDENTITY PRIMARY KEY,IdTipoHabitacion INT NOT NULL REFERENCES hab.TipoHabitacion(IdTipoHabitacion),IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),UNIQUE(IdTipoHabitacion,IdAmenidad));
  IF OBJECT_ID('hab.HabitacionAmenidad','U') IS NULL CREATE TABLE hab.HabitacionAmenidad(IdHabitacionAmenidad INT IDENTITY PRIMARY KEY,IdHabitacion INT NOT NULL REFERENCES hab.Habitacion(IdHabitacion),IdAmenidad INT NOT NULL REFERENCES hab.Amenidad(IdAmenidad),UNIQUE(IdHabitacion,IdAmenidad));
  IF COL_LENGTH('seg.Rol','Ambito') IS NULL
  BEGIN
   EXEC(N'ALTER TABLE seg.Rol ADD Ambito VARCHAR(7) NULL');
   EXEC(N'UPDATE seg.Rol SET Ambito=CASE WHEN Codigo=''CLIENTE'' THEN ''APP'' ELSE ''SISTEMA'' END');
   EXEC(N'ALTER TABLE seg.Rol ALTER COLUMN Ambito VARCHAR(7) NOT NULL');
  END;
  IF COL_LENGTH('seg.Rol','NivelAutoridad') IS NULL EXEC(N'ALTER TABLE seg.Rol ADD NivelAutoridad INT NOT NULL DEFAULT 0');
  EXEC(N'UPDATE seg.Rol SET NivelAutoridad=50 WHERE Codigo=''ADMIN'';
   IF NOT EXISTS(SELECT 1 FROM seg.Rol WHERE Codigo=''JEFE'') INSERT seg.Rol(Codigo,Nombre,Ambito,NivelAutoridad) VALUES(''JEFE'',N''Jefe General'',''SISTEMA'',100);
   UPDATE seg.Rol SET NivelAutoridad=100 WHERE Codigo=''JEFE'';');
  INSERT seg.RolModulo(IdRol,IdModulo,PuedeVer,PuedeCrear,PuedeEditar,PuedeAnular)
  SELECT r.IdRol,m.IdModulo,1,1,1,1 FROM seg.Rol r CROSS JOIN seg.Modulo m WHERE r.Codigo='JEFE' AND NOT EXISTS(SELECT 1 FROM seg.RolModulo x WHERE x.IdRol=r.IdRol AND x.IdModulo=m.IdModulo);
  IF OBJECT_ID('seg.UsuarioFoto','U') IS NULL CREATE TABLE seg.UsuarioFoto(IdUsuario INT PRIMARY KEY REFERENCES seg.Usuario(IdUsuario),RutaArchivo VARCHAR(100) NOT NULL UNIQUE,FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  IF OBJECT_ID('seg.Aprovisionamiento','U') IS NULL CREATE TABLE seg.Aprovisionamiento(Clave VARCHAR(50) PRIMARY KEY,IdUsuario INT NOT NULL REFERENCES seg.Usuario(IdUsuario),FechaRegistro DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME());
  INSERT seg.Aprovisionamiento(Clave,IdUsuario) SELECT TOP(1) 'JEFE_INICIAL',ur.IdUsuario FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE r.Codigo='JEFE' AND NOT EXISTS(SELECT 1 FROM seg.Aprovisionamiento WHERE Clave='JEFE_INICIAL') ORDER BY ur.IdUsuario;
  IF OBJECT_ID(N'seg.sp_ObtenerEstadoSesion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerEstadoSesion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT SecurityStamp, Activo FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END';

  IF OBJECT_ID(N'seg.sp_ObtenerUsuario',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerUsuario @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Login VARCHAR(150) = (SELECT NombreUsuario FROM seg.Usuario WHERE IdUsuario = @IdUsuario);
    EXEC seg.sp_ObtenerUsuarioLogin @Login;      -- con NULL devuelve el conjunto vacío
END';

  IF OBJECT_ID(N'seg.sp_CambiarPassword',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarPassword @IdUsuario INT, @PasswordHash VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE seg.Usuario SET PasswordHash = @PasswordHash, DebeCambiarPassword = 0
    WHERE IdUsuario = @IdUsuario AND Activo = 1;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_ExigirCambioPassword',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ExigirCambioPassword @IdUsuarioAdmin INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''C'';
    UPDATE seg.Usuario SET DebeCambiarPassword = 1 WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_CambiarEstadoUsuario',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarEstadoUsuario @IdUsuarioAdmin INT, @IdUsuario INT, @Activo BIT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''E'';
    IF @IdUsuarioAdmin = @IdUsuario AND @Activo = 0 THROW 50109, N''Un usuario no puede desactivarse a sí mismo.'', 1;
    UPDATE seg.Usuario SET Activo = @Activo WHERE IdUsuario = @IdUsuario;
    IF @@ROWCOUNT = 0 THROW 50113, N''El usuario no existe o está inactivo.'', 1;
END';

  IF OBJECT_ID(N'seg.sp_HayAdministrador',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_HayAdministrador
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                            JOIN seg.Usuario u ON u.IdUsuario = ur.IdUsuario
                            WHERE r.Codigo = ''ADMIN'' AND u.Activo = 1), 1, 0) AS BIT) AS HayAdministrador;
END';

  IF OBJECT_ID(N'seg.sp_ExisteRol',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ExisteRol @CodigoRol VARCHAR(30)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT CAST(IIF(EXISTS (SELECT 1 FROM seg.Rol WHERE Codigo = @CodigoRol AND Activo = 1), 1, 0) AS BIT) AS Existe;
END';

  IF OBJECT_ID(N'seg.sp_ListarRoles',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarRoles @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''V'';
    SELECT r.Codigo, r.Nombre, r.Ambito, r.Activo, m.Codigo AS Modulo, m.Nombre AS NombreModulo,
           rm.PuedeVer, rm.PuedeCrear, rm.PuedeEditar, rm.PuedeAnular
    FROM seg.Rol r
    LEFT JOIN seg.RolModulo rm ON rm.IdRol = r.IdRol
    LEFT JOIN seg.Modulo m     ON m.IdModulo = rm.IdModulo
    ORDER BY r.Ambito, r.Nombre, m.Nombre;
END';

  IF OBJECT_ID(N'hab.sp_CambiarTipoHabitacion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_CambiarTipoHabitacion @IdHabitacion INT, @IdTipoHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N''La habitación no existe.'', 1;
    IF NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion AND Activo = 1)
        THROW 50143, N''El tipo de habitación no existe o está inactivo.'', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- que nadie reserve la habitación mientras cambia
        IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = ''ACTIVA''
                     AND r.Estado IN (''PENDIENTE'',''CONFIRMADA'',''CHECKIN'') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50142, N''La habitación tiene reservaciones vigentes: reubíquelas antes de cambiar su tipo.'', 1;
        UPDATE hab.Habitacion SET IdTipoHabitacion = @IdTipoHabitacion WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END';

  IF OBJECT_ID(N'hab.sp_CambiarActivaHabitacion',N'P') IS NULL
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_CambiarActivaHabitacion @IdHabitacion INT, @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''A'';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50144, N''La habitación no existe.'', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        IF @Activa = 0 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                   WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = ''ACTIVA''
                                     AND r.Estado IN (''PENDIENTE'',''CONFIRMADA'',''CHECKIN'') AND lin.FechaHasta > CAST(SYSDATETIME() AS DATE))
            THROW 50145, N''La habitación tiene reservaciones vigentes: reubíquelas antes de desactivarla.'', 1;
        UPDATE hab.Habitacion SET Activa = @Activa WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END';
  IF OBJECT_ID(N'seg.sp_ListarUsuarios',N'P') IS NULL
  BEGIN
   IF OBJECT_ID(N'dbo.Persona',N'U') IS NOT NULL EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarUsuarios @IdUsuarioAdmin INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin, ''SEGURIDAD'', ''V'';
    SELECT u.IdUsuario, u.NombreUsuario, CONCAT(p.Nombre, '' '', p.Apellidos) AS NombreCompleto, p.Correo, u.Activo,
           u.DebeCambiarPassword, u.BloqueadoHasta, u.UltimoAcceso,
           (SELECT STRING_AGG(r.Codigo, '','') WITHIN GROUP (ORDER BY r.Codigo)
            FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE ur.IdUsuario = u.IdUsuario) AS Roles
    FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona = u.IdUsuario
    ORDER BY u.NombreUsuario;
END';
   ELSE EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ListarUsuarios @IdUsuarioAdmin INT WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuarioAdmin,''SEGURIDAD'',''V'';
 SELECT u.IdUsuario,u.NombreUsuario,CONCAT(COALESCE(e.Nombre,c.Nombre),N'' '',COALESCE(e.Apellidos,c.Apellidos)) NombreCompleto,
 u.Correo,u.Activo,u.DebeCambiarPassword,u.BloqueadoHasta,u.UltimoAcceso,
 (SELECT STRING_AGG(r.Codigo,'','') WITHIN GROUP(ORDER BY r.Codigo) FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol WHERE ur.IdUsuario=u.IdUsuario) Roles
 FROM seg.Usuario u LEFT JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario ORDER BY u.NombreUsuario;
END;';
  END;

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarLogin @Login VARCHAR(150)=NULL,@IdUsuario INT=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 p.Correo,
 p.Nombre,
 p.Apellidos,
 u.PasswordHash,
 u.SecurityStamp,
 u.Activo,
 u.DebeCambiarPassword,
 u.BloqueadoHasta,CAST(IIF(u.BloqueadoHasta>SYSDATETIME(),1,0) AS BIT) Bloqueado,
 CAST(IIF(EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Ambito=''''SISTEMA''''),1,0) AS BIT) AccesoSistema,
 CAST(IIF(EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Ambito=''''APP''''),1,0) AS BIT) AccesoApp

 FROM seg.Usuario u
 JOIN dbo.Persona p ON p.IdPersona=u.IdUsuario
 WHERE (@Id IS NOT NULL
 AND u.IdUsuario=@Id) OR (@Id IS NULL
 AND (u.NombreUsuario=@L OR p.Correo=@L))'',N''@Id INT,@L VARCHAR(150)'',@IdUsuario,@Login;
 ELSE
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 u.Correo,COALESCE(e.Nombre,c.Nombre,'''''''') Nombre,COALESCE(e.Apellidos,c.Apellidos,'''''''') Apellidos,
 u.PasswordHash,
 u.SecurityStamp,
 u.Activo,
 u.DebeCambiarPassword,
 u.BloqueadoHasta,CAST(IIF(u.BloqueadoHasta>SYSDATETIME(),1,0) AS BIT) Bloqueado,
 CAST(IIF(u.TipoUsuario=''''EMPLEADO''''
 AND EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=u.IdUsuario
 AND r.Activo=1
 AND r.Codigo<>''''CLIENTE''''),1,0) AS BIT) AccesoSistema,
 CAST(IIF(u.TipoUsuario=''''CLIENTE'''',1,0) AS BIT) AccesoApp

 FROM seg.Usuario u LEFT
 JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT
 JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario
 WHERE (@Id IS NOT NULL
 AND u.IdUsuario=@Id) OR (@Id IS NULL
 AND (u.NombreUsuario=@L OR u.Correo=@L))'',N''@Id INT,@L VARCHAR(150)'',@IdUsuario,@Login;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RolesSesion @IdUsuario INT WITH EXECUTE AS OWNER AS
BEGIN SET NOCOUNT ON; SELECT r.Codigo,r.Nombre,r.NivelAutoridad
 FROM seg.Rol r
 JOIN seg.UsuarioRol ur ON ur.IdRol=r.IdRol
 WHERE ur.IdUsuario=@IdUsuario
 AND r.Activo=1 ORDER BY r.NivelAutoridad DESC,r.Codigo; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_ConsultarPerfil @IdUsuario INT WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON;
 IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,
 p.Nombre,
 p.Apellidos,
 p.Correo,
 p.Telefono,
 u.Activo,
 u.DebeCambiarPassword,f.RutaArchivo
 FROM seg.Usuario u
 JOIN dbo.Persona p ON p.IdPersona=u.IdUsuario LEFT
 JOIN seg.UsuarioFoto f ON f.IdUsuario=u.IdUsuario
 WHERE u.IdUsuario=@Id'',N''@Id INT'',@IdUsuario;
 ELSE
  EXEC sys.sp_executesql N''SELECT u.IdUsuario,
 u.NombreUsuario,COALESCE(e.Nombre,c.Nombre,'''''''') Nombre,COALESCE(e.Apellidos,c.Apellidos,'''''''') Apellidos,
 u.Correo,COALESCE(e.Telefono,c.Telefono) Telefono,
 u.Activo,
 u.DebeCambiarPassword,f.RutaArchivo
 FROM seg.Usuario u LEFT
 JOIN rh.Empleado e ON e.IdUsuario=u.IdUsuario LEFT
 JOIN res.Cliente c ON c.IdUsuario=u.IdUsuario LEFT
 JOIN seg.UsuarioFoto f ON f.IdUsuario=u.IdUsuario
 WHERE u.IdUsuario=@Id'',N''@Id INT'',@IdUsuario;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_EditarPerfil @IdUsuario INT,@Nombre NVARCHAR(60),@Apellidos NVARCHAR(100),@Correo VARCHAR(150),@Telefono VARCHAR(20)=NULL WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRY
  BEGIN TRAN;
  IF NOT EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE IdUsuario=@IdUsuario
 AND Activo=1) THROW 50110,N''Cuenta no disponible.'',1;
  IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
   EXEC sys.sp_executesql N''UPDATE dbo.Persona SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdPersona=@Id'',N''@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@Id INT'',@Nombre,@Apellidos,@Correo,@Telefono,@IdUsuario;
  ELSE
  BEGIN
   EXEC sys.sp_executesql N''UPDATE seg.Usuario SET Correo=@C
 WHERE IdUsuario=@Id; UPDATE rh.Empleado SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdUsuario=@Id; UPDATE res.Cliente SET Nombre=@N,Apellidos=@A,Correo=@C,Telefono=@T
 WHERE IdUsuario=@Id'',N''@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@Id INT'',@Nombre,@Apellidos,@Correo,@Telefono,@IdUsuario;
  END;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarNombreUsuario @IdUsuario INT,@NombreUsuario VARCHAR(50) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF LEN(@NombreUsuario)<4 OR @NombreUsuario LIKE ''%[^A-Za-z0-9._-]%'' COLLATE Latin1_General_100_BIN2 THROW 50931,N''Nombre de usuario inválido.'',1;
 BEGIN TRY
  BEGIN TRAN;
  IF EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE NombreUsuario=@NombreUsuario
 AND IdUsuario<>@IdUsuario) THROW 50932,N''El nombre de usuario ya está registrado.'',1;
  UPDATE seg.Usuario SET NombreUsuario=@NombreUsuario
 WHERE IdUsuario=@IdUsuario
 AND Activo=1;
  IF @@ROWCOUNT<>1 THROW 50110,N''Cuenta no disponible.'',1;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarFotoPerfil @IdUsuario INT,@RutaArchivo VARCHAR(100) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF @RutaArchivo LIKE ''%/%'' OR @RutaArchivo LIKE ''%\%'' OR @RutaArchivo LIKE ''%:%'' THROW 50933,N''Referencia de fotografía inválida.'',1;
 BEGIN TRY
  BEGIN TRAN;
  IF NOT EXISTS(SELECT 1
 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK)
 WHERE IdUsuario=@IdUsuario
 AND Activo=1) THROW 50110,N''Cuenta no disponible.'',1;
  UPDATE seg.UsuarioFoto SET RutaArchivo=@RutaArchivo,FechaRegistro=SYSUTCDATETIME()
 WHERE IdUsuario=@IdUsuario;
  IF @@ROWCOUNT=0 INSERT seg.UsuarioFoto(IdUsuario,RutaArchivo) VALUES(@IdUsuario,@RutaArchivo);
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_EstadoAprovisionamiento AS
BEGIN
 SET NOCOUNT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1 THROW 50100,N''El aprovisionamiento exige una identidad de instalación autorizada.'',1;
 SELECT CAST(IIF(EXISTS(SELECT 1
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'') OR EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE r.Codigo=''JEFE''),1,0) AS BIT) Inicializado;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_AprovisionarJefe
 @NombreUsuario VARCHAR(50),@PasswordHash VARCHAR(255),@Nombre NVARCHAR(60),@Apellidos NVARCHAR(100),@Correo VARCHAR(150),
 @TipoIdentificacion VARCHAR(15),@Identificacion VARCHAR(30),@Telefono VARCHAR(20)=NULL,
 @IdPuesto INT,@TipoSalario VARCHAR(10),@MontoSalario DECIMAL(12,2),@FechaIngreso DATE
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1 THROW 50100,N''El aprovisionamiento exige una identidad de instalación autorizada.'',1;
 BEGIN TRY
  BEGIN TRAN;
  DECLARE @r INT,@Id INT;
  EXEC @r=sys.sp_getapplock @Resource=N''HotelDB.JefeInicial'',@LockMode=''Exclusive'',@LockOwner=''Transaction'',@LockTimeout=10000;
  IF @r<0 THROW 50082,N''Hay otro aprovisionamiento en curso.'',1;
  IF EXISTS(SELECT 1
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'')
  BEGIN
   SELECT IdUsuario,CAST(0 AS BIT) Creado
 FROM seg.Aprovisionamiento
 WHERE Clave=''JEFE_INICIAL'';
   COMMIT; RETURN;
  END;
  SELECT TOP(1) @Id=ur.IdUsuario
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE r.Codigo=''JEFE'' ORDER BY ur.IdUsuario;
  IF @Id IS NOT NULL
  BEGIN
   INSERT seg.Aprovisionamiento(Clave,IdUsuario) VALUES(''JEFE_INICIAL'',@Id);
   SELECT @Id IdUsuario,CAST(0 AS BIT) Creado; COMMIT; RETURN;
  END;
  IF EXISTS(SELECT 1
 FROM seg.Usuario
 WHERE NombreUsuario=@NombreUsuario) THROW 50934,N''El usuario solicitado ya pertenece a otra cuenta. No se modificó.'',1;
  IF NOT EXISTS(SELECT 1
 FROM rh.Puesto
 WHERE IdPuesto=@IdPuesto
 AND Activo=1) THROW 50935,N''Indique un puesto activo existente.'',1;
  IF OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL
   EXEC sys.sp_executesql N''IF EXISTS(SELECT 1
 FROM dbo.Persona
 WHERE Correo=@C OR (TipoIdentificacion=@TI
 AND Identificacion=@I)) THROW 50936,N''''La persona ya existe. Revise el vínculo antes de aprovisionar.'''',1;
    INSERT dbo.Persona(TipoIdentificacion,Identificacion,Nombre,Apellidos,Correo,Telefono) VALUES(@TI,@I,@N,@A,@C,@T);
    SET @Id=CONVERT(INT,SCOPE_IDENTITY());
    INSERT rh.Empleado(IdEmpleado,IdPuesto,TipoSalario,MontoSalario,FechaIngreso) VALUES(@Id,@P,@TS,@M,@F);
    INSERT seg.Usuario(IdUsuario,NombreUsuario,PasswordHash,DebeCambiarPassword) VALUES(@Id,@U,@H,1);'',
    N''@TI VARCHAR(15),@I VARCHAR(30),@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@P INT,@TS VARCHAR(10),@M DECIMAL(12,2),@F DATE,@U VARCHAR(50),@H VARCHAR(255),@Id INT OUTPUT'',
    @TipoIdentificacion,@Identificacion,@Nombre,@Apellidos,@Correo,@Telefono,@IdPuesto,@TipoSalario,@MontoSalario,@FechaIngreso,@NombreUsuario,@PasswordHash,@Id OUTPUT;
  ELSE
   EXEC sys.sp_executesql N''IF EXISTS(SELECT 1
 FROM rh.Empleado
 WHERE Identificacion=@I OR Correo=@C) THROW 50936,N''''El empleado ya existe. Revise el vínculo antes de aprovisionar.'''',1;
    INSERT seg.Usuario(NombreUsuario,Correo,PasswordHash,TipoUsuario,DebeCambiarPassword) VALUES(@U,@C,@H,''''EMPLEADO'''',1);
    SET @Id=CONVERT(INT,SCOPE_IDENTITY());
    INSERT rh.Empleado(IdUsuario,Identificacion,Nombre,Apellidos,Correo,Telefono,IdPuesto,TipoSalario,MontoSalario,FechaIngreso) VALUES(@Id,@I,@N,@A,@C,@T,@P,@TS,@M,@F);'',
    N''@I VARCHAR(30),@N NVARCHAR(60),@A NVARCHAR(100),@C VARCHAR(150),@T VARCHAR(20),@P INT,@TS VARCHAR(10),@M DECIMAL(12,2),@F DATE,@U VARCHAR(50),@H VARCHAR(255),@Id INT OUTPUT'',
    @Identificacion,@Nombre,@Apellidos,@Correo,@Telefono,@IdPuesto,@TipoSalario,@MontoSalario,@FechaIngreso,@NombreUsuario,@PasswordHash,@Id OUTPUT;
  INSERT seg.UsuarioRol(IdUsuario,IdRol) SELECT @Id,IdRol
 FROM seg.Rol
 WHERE Codigo=''JEFE'';
  INSERT seg.Aprovisionamiento(Clave,IdUsuario) VALUES(''JEFE_INICIAL'',@Id);
  COMMIT;
  SELECT @Id IdUsuario,CAST(1 AS BIT) Creado;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER seg.trg_Aprovisionamiento_Inmutable ON seg.Aprovisionamiento INSTEAD OF UPDATE,DELETE AS
BEGIN THROW 50937,N''El registro de aprovisionamiento es permanente y no se reinicia.'',1; END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER TRIGGER seg.trg_UsuarioRol_Jerarquia ON seg.UsuarioRol AFTER INSERT,UPDATE,DELETE AS
BEGIN
 SET NOCOUNT ON;
 DECLARE @Actor INT=TRY_CAST(SESSION_CONTEXT(N''IdUsuario'') AS INT);
 IF EXISTS(SELECT 1
 FROM inserted i
 JOIN seg.Rol r ON r.IdRol=i.IdRol
 WHERE r.Codigo=''JEFE'')
    OR EXISTS(SELECT 1
 FROM deleted d
 JOIN seg.Rol r ON r.IdRol=d.IdRol
 WHERE r.Codigo=''JEFE'')
 BEGIN
  IF @Actor IS NOT NULL
 AND NOT EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 WHERE ur.IdUsuario=@Actor
 AND r.Codigo=''JEFE'')
   THROW 50100,N''Solo el Jefe General puede administrar el rol JEFE.'',1;
  IF @Actor IS NULL
 AND ISNULL(IS_MEMBER(''db_owner''),0)<>1
 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1
   THROW 50100,N''No existe un actor autorizado para administrar el rol JEFE.'',1;
 END;
 IF EXISTS(SELECT 1
 FROM deleted d
 JOIN seg.Rol r ON r.IdRol=d.IdRol
 WHERE r.Codigo=''JEFE'')
   
 AND NOT EXISTS(SELECT 1
 FROM seg.UsuarioRol ur
 JOIN seg.Rol r ON r.IdRol=ur.IdRol
 JOIN seg.Usuario u ON u.IdUsuario=ur.IdUsuario
 WHERE r.Codigo=''JEFE''
 AND u.Activo=1)
   THROW 50938,N''No se puede quitar el último Jefe General activo.'',1;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_CambiarPasswordVerificado @IdUsuario INT,@PasswordHash VARCHAR(255),@HashEsperado VARCHAR(255) WITH EXECUTE AS OWNER AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 BEGIN TRY
  BEGIN TRANSACTION;
  IF NOT EXISTS(SELECT 1 FROM seg.Usuario WITH(UPDLOCK,HOLDLOCK) WHERE IdUsuario=@IdUsuario AND Activo=1 AND PasswordHash=@HashEsperado)
   THROW 50082,N''La cuenta cambió durante la operación. Inicie sesión nuevamente.'',1;
  EXEC seg.sp_CambiarPassword @IdUsuario=@IdUsuario,@PasswordHash=@PasswordHash;
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RequisitosAprovisionamiento AS
BEGIN
 SET NOCOUNT ON;
 IF ISNULL(IS_MEMBER(''db_owner''),0)<>1 AND ISNULL(IS_SRVROLEMEMBER(''sysadmin''),0)<>1
  THROW 50100,N''Se requiere una identidad de instalación autorizada.'',1;
 SELECT CAST(IIF(OBJECT_ID(''dbo.Persona'',''U'') IS NOT NULL,1,0) AS BIT) RequiereTipoIdentificacion;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_TocarVersionHabitacion @IdHabitacion INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''E'';
 UPDATE hab.Habitacion SET Estado=Estado WHERE IdHabitacion=@IdHabitacion;
 IF @@ROWCOUNT<>1 THROW 50144,N''La habitación no existe.'',1;
END;';

  EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_RegistrarHabitacion
 @IdHabitacion INT OUTPUT,@IdEdificio INT,@IdPiso INT,@NumeroEnPiso TINYINT,
 @IdTipoHabitacion INT,@Estado VARCHAR(15),@Amenidades NVARCHAR(MAX),@IdUsuario INT
AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''C'';
 IF @Estado IS NULL OR @Estado NOT IN(''DISPONIBLE'',''LIMPIEZA'',''MANTENIMIENTO'',''FUERA_SERVICIO'') THROW 50915,N''Estado inicial inválido.'',1;
 IF ISJSON(@Amenidades)<>1 OR LEFT(LTRIM(@Amenidades),1)<>''['' THROW 50911,N''Amenidades inválidas.'',1;
 IF EXISTS(SELECT 1 FROM OPENJSON(@Amenidades) WHERE type<>2 OR TRY_CONVERT(INT,value) IS NULL) OR (SELECT COUNT(*) FROM OPENJSON(@Amenidades))>100
  THROW 50911,N''Amenidades inválidas.'',1;
 BEGIN TRY
  SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
  BEGIN TRAN;
  EXEC res.sp_BloquearDisponibilidad;
  DECLARE @Codigo CHAR(1),@NumeroPiso TINYINT;
  SELECT @Codigo=e.Codigo,@NumeroPiso=p.Numero FROM hab.Piso p JOIN hab.Edificio e ON e.IdEdificio=p.IdEdificio
  WHERE p.IdPiso=@IdPiso AND e.IdEdificio=@IdEdificio AND e.Numero BETWEEN 1 AND 4 AND p.Numero BETWEEN 1 AND 6;
  IF @Codigo IS NULL OR @NumeroEnPiso NOT BETWEEN 1 AND 10 THROW 50915,N''Ubicación física inválida.'',1;
  IF (SELECT COUNT(*) FROM hab.Habitacion WITH(UPDLOCK,HOLDLOCK))>=240 THROW 50916,N''El inventario está completo.'',1;
  IF EXISTS(SELECT 1 FROM hab.Habitacion WHERE IdPiso=@IdPiso AND NumeroEnPiso=@NumeroEnPiso) THROW 50917,N''La ubicación ya está registrada.'',1;
  IF NOT EXISTS(SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion=@IdTipoHabitacion AND Activo=1) THROW 50143,N''Tipo no disponible.'',1;
  IF EXISTS(SELECT 1 FROM OPENJSON(@Amenidades) j WHERE NOT EXISTS(SELECT 1 FROM hab.Amenidad a WHERE a.IdAmenidad=CONVERT(INT,j.value) AND a.Activa=1))
   THROW 50913,N''Una amenidad no existe o está inactiva.'',1;
  INSERT hab.Habitacion(IdPiso,NumeroEnPiso,Codigo,IdTipoHabitacion,Estado,Activa)
  VALUES(@IdPiso,@NumeroEnPiso,CONCAT(@Codigo,''-'',@NumeroPiso,RIGHT(CONCAT(''0'',@NumeroEnPiso),2)),@IdTipoHabitacion,@Estado,1);
  SET @IdHabitacion=CONVERT(INT,SCOPE_IDENTITY());
  INSERT hab.HabitacionAmenidad(IdHabitacion,IdAmenidad) SELECT @IdHabitacion,CONVERT(INT,value) FROM OPENJSON(@Amenidades) GROUP BY CONVERT(INT,value);
  COMMIT;
 END TRY
 BEGIN CATCH
  IF @@TRANCOUNT>0 ROLLBACK;
  THROW;
 END CATCH;
END;';

  IF OBJECT_ID('hab.sp_AdministrarFotoHabitacion','P') IS NULL EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_AdministrarFotoHabitacion
    @IdHabitacion INT,
    @RowVersion BINARY(8),
    @Operacion VARCHAR(10),
    @IdUsuario INT,
    @IdFoto INT = NULL,
    @RutaArchivo VARCHAR(100) = NULL,
    @EsPrincipal BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF @Operacion NOT IN (''AGREGAR'',''ELIMINAR'',''PRINCIPAL'') OR @Operacion IS NULL
        THROW 50920, N''Operación de fotografía inválida.'', 1;
    BEGIN TRY
        BEGIN TRANSACTION;
        EXEC res.sp_BloquearDisponibilidad;
        DECLARE @Actual BINARY(8);
        SELECT @Actual = RowVer FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Actual IS NULL THROW 50030, N''La habitación no existe.'', 1;
        IF @RowVersion IS NULL OR @Actual <> @RowVersion
            THROW 50082, N''Otro usuario modificó la habitación. Vuelva a consultarla antes de guardar.'', 1;
        IF @Operacion = ''AGREGAR''
        BEGIN
            IF @RutaArchivo IS NULL OR @RutaArchivo LIKE ''%/%'' OR @RutaArchivo LIKE ''%\%'' OR @RutaArchivo LIKE ''%:%''
                THROW 50921, N''Referencia de fotografía inválida.'', 1;
            DECLARE @Cantidad INT = (SELECT COUNT(*) FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion);
            IF @Cantidad >= 12 THROW 50922, N''Se permiten hasta 12 fotografías por habitación.'', 1;
            IF @Cantidad = 0 SET @EsPrincipal = 1;
            IF @EsPrincipal = 1 UPDATE hab.HabitacionFoto SET EsPrincipal = 0 WHERE IdHabitacion = @IdHabitacion;
            DECLARE @Orden INT = ISNULL((SELECT MAX(OrdenVisualizacion) + 1 FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion), 0);
            INSERT hab.HabitacionFoto(IdHabitacion, RutaArchivo, EsPrincipal, OrdenVisualizacion)
            VALUES (@IdHabitacion, @RutaArchivo, @EsPrincipal, @Orden);
        END
        ELSE
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.HabitacionFoto WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion)
                THROW 50030, N''La fotografía no pertenece a esta habitación.'', 1;
            IF @Operacion = ''PRINCIPAL''
            BEGIN
                UPDATE hab.HabitacionFoto SET EsPrincipal = 0 WHERE IdHabitacion = @IdHabitacion;
                UPDATE hab.HabitacionFoto SET EsPrincipal = 1 WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion;
            END
            ELSE
            BEGIN
                DELETE hab.HabitacionFoto WHERE IdFoto = @IdFoto AND IdHabitacion = @IdHabitacion;
                IF NOT EXISTS (SELECT 1 FROM hab.HabitacionFoto WHERE IdHabitacion = @IdHabitacion AND EsPrincipal = 1)
                BEGIN
                    DECLARE @Siguiente INT = (SELECT TOP (1) IdFoto FROM hab.HabitacionFoto
                        WHERE IdHabitacion = @IdHabitacion ORDER BY OrdenVisualizacion, IdFoto);
                    UPDATE hab.HabitacionFoto SET EsPrincipal = 1 WHERE IdFoto = @Siguiente;
                END;
            END;
        END;
        -- Una modificación de la galería también invalida versiones anteriores de la habitación.
        UPDATE hab.Habitacion SET Activa = Activa WHERE IdHabitacion = @IdHabitacion;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;';
  IF OBJECT_ID('hab.vw_AmenidadesHabitacion','V') IS NULL EXEC sys.sp_executesql N'CREATE VIEW hab.vw_AmenidadesHabitacion
AS
SELECT h.IdHabitacion, h.Codigo AS Habitacion, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(0 AS BIT) AS EsExtra
FROM hab.Habitacion h
JOIN hab.TipoHabitacionAmenidad ta ON ta.IdTipoHabitacion = h.IdTipoHabitacion
JOIN hab.Amenidad a ON a.IdAmenidad = ta.IdAmenidad AND a.Activa = 1
UNION ALL
SELECT h.IdHabitacion, h.Codigo, a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, CAST(1 AS BIT)
FROM hab.HabitacionAmenidad ha
JOIN hab.Habitacion h ON h.IdHabitacion = ha.IdHabitacion
JOIN hab.Amenidad a   ON a.IdAmenidad = ha.IdAmenidad AND a.Activa = 1
WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad ta
                  WHERE ta.IdTipoHabitacion = h.IdTipoHabitacion AND ta.IdAmenidad = ha.IdAmenidad);';
  IF OBJECT_ID('hab.sp_ConfigurarAmenidad','P') IS NULL
     OR CHARINDEX(N'Este procedimiento requiere una habitación.',OBJECT_DEFINITION(OBJECT_ID('hab.sp_ConfigurarAmenidad')))>0
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_ConfigurarAmenidad @IdAmenidad INT, @Asignar BIT, @IdTipoHabitacion INT = NULL, @IdHabitacion INT = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', ''E'';
    IF (@IdTipoHabitacion IS NULL AND @IdHabitacion IS NULL) OR (@IdTipoHabitacion IS NOT NULL AND @IdHabitacion IS NOT NULL)
        THROW 50141, N''Indique el tipo de habitación o la habitación (solo uno de los dos).'', 1;
    IF @IdTipoHabitacion IS NOT NULL
    BEGIN
        IF @Asignar = 1
            INSERT hab.TipoHabitacionAmenidad(IdTipoHabitacion, IdAmenidad)
            SELECT @IdTipoHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.TipoHabitacionAmenidad WHERE IdTipoHabitacion = @IdTipoHabitacion AND IdAmenidad = @IdAmenidad;
    END
    ELSE
    BEGIN
        IF @Asignar = 1
            INSERT hab.HabitacionAmenidad(IdHabitacion, IdAmenidad)
            SELECT @IdHabitacion, @IdAmenidad
            WHERE NOT EXISTS (SELECT 1 FROM hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad);
        ELSE
            DELETE hab.HabitacionAmenidad WHERE IdHabitacion = @IdHabitacion AND IdAmenidad = @IdAmenidad;
    END
END';
  -- Solo se adaptan las firmas antiguas; si las firmas del compañero ya están instaladas no se tocan.
  IF OBJECT_ID('dbo.Persona','U') IS NULL
   EXEC(N'CREATE OR ALTER PROCEDURE seg.sp_ObtenerUsuarioLogin @Login VARCHAR(150) WITH EXECUTE AS OWNER AS BEGIN SET NOCOUNT ON; EXEC seg.sp_ConsultarLogin @Login=@Login; END');
  IF EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_GuardarRefreshToken') AND name='@Expira')
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_GuardarRefreshToken @IdUsuario INT, @TokenHash BINARY(32),
                                            @Ip VARCHAR(45) = NULL, @Dispositivo VARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT), SYSDATETIME());
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHash, @Expira, @Ip, @Dispositivo);
    SELECT @Expira AS FechaExpiracion;
END';
  IF EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_RotarRefreshToken') AND name='@Expira')
   EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE seg.sp_RotarRefreshToken @TokenHashActual BINARY(32), @TokenHashNuevo BINARY(32), @Ip VARCHAR(45) = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Id BIGINT, @IdUsuario INT, @Revocado DATETIME2(0), @Exp DATETIME2(0), @Disp VARCHAR(100),
            @Expira DATETIME2(0) = DATEADD(DAY, CAST(dbo.fn_Param(''DIAS_VIGENCIA_REFRESH_TOKEN'') AS INT), SYSDATETIME());
    BEGIN TRAN;
    SELECT @Id = IdRefreshToken, @IdUsuario = IdUsuario, @Revocado = FechaRevocacion, @Exp = FechaExpiracion, @Disp = Dispositivo
    FROM seg.RefreshToken WITH (UPDLOCK, HOLDLOCK) WHERE TokenHash = @TokenHashActual;
    IF @Id IS NULL BEGIN ROLLBACK; THROW 50110, N''Token inválido.'', 1; END
    IF @Revocado IS NOT NULL
    BEGIN
        UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME() WHERE IdUsuario = @IdUsuario AND FechaRevocacion IS NULL;
        UPDATE seg.Usuario SET SecurityStamp = NEWID() WHERE IdUsuario = @IdUsuario;
        COMMIT;
        THROW 50111, N''Token reutilizado: por seguridad se cerraron todas las sesiones del usuario.'', 1;
    END
    IF @Exp <= SYSDATETIME() OR NOT EXISTS (SELECT 1 FROM seg.Usuario WHERE IdUsuario = @IdUsuario AND Activo = 1)
    BEGIN ROLLBACK; THROW 50112, N''Sesión expirada.'', 1; END
    UPDATE seg.RefreshToken SET FechaRevocacion = SYSDATETIME(), ReemplazadoPor = @TokenHashNuevo WHERE IdRefreshToken = @Id;
    INSERT seg.RefreshToken(IdUsuario, TokenHash, FechaExpiracion, IpOrigen, Dispositivo)
    VALUES (@IdUsuario, @TokenHashNuevo, @Expira, @Ip, @Disp);
    COMMIT;
    SELECT IdUsuario, SecurityStamp, @Expira AS FechaExpiracion FROM seg.Usuario WHERE IdUsuario = @IdUsuario;
END';
  IF NOT EXISTS(SELECT 1 FROM sys.parameters WHERE object_id=OBJECT_ID('seg.sp_RegistrarIntentoLogin') AND name='@Origen')
  BEGIN
   DECLARE @def NVARCHAR(MAX)=OBJECT_DEFINITION(OBJECT_ID('seg.sp_RegistrarIntentoLogin'));
   IF CHARINDEX(N'@Dispositivo NVARCHAR(100) = NULL',@def)=0 THROW 50992,N'Firma de login antigua no reconocida; revisar antes de alterar.',1;
   SET @def=REPLACE(@def,N'CREATE PROCEDURE',N'CREATE OR ALTER PROCEDURE');
   SET @def=REPLACE(@def,N'@Dispositivo NVARCHAR(100) = NULL',N'@Dispositivo NVARCHAR(100) = NULL, @Origen VARCHAR(3) = NULL');
   EXEC sys.sp_executesql @def;
  END;
  IF NOT EXISTS(SELECT 1 FROM dbo.Parametro WHERE Clave='DIAS_VIGENCIA_REFRESH_TOKEN')
   INSERT dbo.Parametro(Clave,Valor,Descripcion) VALUES('DIAS_VIGENCIA_REFRESH_TOKEN',7,N'Vigencia de refresh del script aprobado');
  DENY EXECUTE ON seg.sp_AprovisionarJefe TO rol_api;
  DENY EXECUTE ON seg.sp_EstadoAprovisionamiento TO rol_api;
  DENY EXECUTE ON seg.sp_RequisitosAprovisionamiento TO rol_api;
  INSERT dbo.VersionEsquema(Version,Nombre) VALUES(8,N'Integración con backend actualizado, perfil y gestión de habitaciones');
 END;
 COMMIT;
END TRY
BEGIN CATCH
 IF @@TRANCOUNT>0 ROLLBACK;
 THROW;
END CATCH;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/009_Bloqueo_Gestion_Habitaciones.sql
-- =====================================================================
-- Conserva el DENY sobre el bloqueo interno de Reservas: solo lo invoca este procedimiento autorizado.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRAN;
    DECLARE @bloqueo INT;
    EXEC @bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',
        @LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
    IF @bloqueo<0 THROW 50900,N'No se pudo bloquear la actualización.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=8)
        THROW 50903,N'Aplique primero la actualización 008.',1;
    IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=9)
    BEGIN
        IF OBJECT_ID('hab.sp_ObtenerHabitacionParaEditar','P') IS NOT NULL
            THROW 50904,N'Existe un procedimiento sin versión registrada; revisar antes de continuar.',1;
        EXEC sys.sp_executesql N'CREATE PROCEDURE hab.sp_ObtenerHabitacionParaEditar
            @IdHabitacion INT,@IdUsuario INT AS
        BEGIN
            SET NOCOUNT ON;
            IF @@TRANCOUNT=0 THROW 50905,N''La edición requiere una transacción.'',1;
            EXEC seg.sp_ExigirPermiso @IdUsuario,''HABITACIONES'',''E'';
            EXEC res.sp_BloquearDisponibilidad;
            SELECT * FROM hab.Habitacion WITH (UPDLOCK,HOLDLOCK) WHERE IdHabitacion=@IdHabitacion;
        END';
        INSERT dbo.VersionEsquema(Version,Nombre)
        VALUES(9,N'Edición de habitaciones compatible con permisos mínimos');
    END;
    COMMIT;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT>0 ROLLBACK;
    THROW;
END CATCH;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/010_Recepcion_Cocina_Planilla_Reportes.sql
-- =====================================================================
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
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/012_Ampliacion_Modulos_Hotel.sql
-- =====================================================================
/* 012 — Ampliación de módulos: Parqueo, Limpieza, Mantenimiento, Coctelería, Aprobaciones,
   Configuración general y Cotizaciones.

   Requisitos: dbo.VersionEsquema con la versión 10 (instalación local: script + 001 + 008 + 009 + 010)
   o con 10 y 11 (Azure). Las definiciones que se reemplazan (coc.sp_CrearPedido, res.sp_CancelarReserva,
   res.sp_RegistrarPago, hab.sp_CambiarEstadoHabitacion) son idénticas en HotelDB_Proyecto.sql y en 011.

   Intercalación: en Azure la base usa SQL_Latin1_General_CP1_CI_AS por defecto, pero todas las columnas
   son Modern_Spanish_CI_AS. Por eso cada columna de texto nueva (tablas, variables tabla, STRING_SPLIT y
   columnas calculadas) declara COLLATE Modern_Spanish_CI_AS; sin eso hay conflictos de intercalación.
   La variable @Calc de res.sp_CancelarReserva conserva el COLLATE que ya tenía Azure.

   Qué hace (todo aditivo):
   - Esquema nuevo adm (aprobaciones y configuración) y 12 tablas nuevas.
   - Columnas nuevas con valor por defecto en dbo.Parametro, coc.CategoriaMenu y coc.Pedido.
   - Módulos, roles y permisos nuevos (no cambia los permisos ya existentes).
   - Procedimientos nuevos y 4 procedimientos existentes ampliados con parámetros OPCIONALES:
     las llamadas actuales del backend siguen funcionando igual.
   - Trigger nuevo que exige la aprobación del Jefe General para cambiar salarios; las tarifas > 15 % y las
     devoluciones excepcionales se controlan en sus procedimientos.
   No elimina tablas ni filas, no cambia valores de parámetros, precios, salarios ni registros financieros,
   no toca usuarios, contraseñas ni las 240 habitaciones.

   Ejecución (una sola vez, con una identidad administrativa, NO con la cuenta de la API):
     sqlcmd -S <servidor> -d HotelDB <autenticación> -b -I -f 65001 -i BaseDatos/Migraciones/012_Ampliacion_Modulos_Hotel.sql
   -b detiene el script en el primer error. Todo corre en UNA transacción: si algo falla no queda nada a medias.
   Si la versión 12 ya está registrada, el script no ejecuta nada (SET NOEXEC).
   Verificación posterior: BaseDatos/Migraciones/Verificar_012.sql (solo lectura).
   Recuperación: ver BaseDatos/Migraciones/README_012.md (reversión y restauración a un punto en el tiempo). */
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
IF OBJECT_ID('dbo.VersionEsquema', 'U') IS NULL
    THROW 51200, N'Falta dbo.VersionEsquema: esta base no tiene el control de versiones esperado.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12)
BEGIN
    PRINT N'La versión 12 ya está aplicada: no se ejecuta nada.';
    SET NOEXEC ON;
END
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 10)
    THROW 51201, N'Aplique primero la actualización 010 (o 011 en Azure).', 1;
IF OBJECT_ID('dbo.Persona', 'U') IS NULL
    THROW 51202, N'Esta actualización requiere el esquema con dbo.Persona.', 1;
IF DB_NAME() NOT LIKE N'HotelDB%'
    THROW 51203, N'Base de datos no reconocida.', 1;
BEGIN TRAN;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
                                  @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51204, N'Otra actualización está en curso.', 1;
-- Fotografía de control: al final se comprueba que no cambió ningún conteo de datos existentes
IF OBJECT_ID('tempdb..#Control012') IS NOT NULL DROP TABLE #Control012;
SELECT (SELECT COUNT(*) FROM hab.Habitacion) AS Habitaciones, (SELECT COUNT(*) FROM res.Reserva) AS Reservas,
       (SELECT COUNT(*) FROM res.Pago) AS Pagos, (SELECT COUNT(*) FROM fac.Factura) AS Facturas,
       (SELECT COUNT(*) FROM rh.Empleado) AS Empleados, (SELECT COUNT(*) FROM seg.Usuario) AS Usuarios,
       (SELECT COUNT(*) FROM seg.UsuarioRol) AS UsuarioRoles, (SELECT COUNT(*) FROM coc.Pedido) AS Pedidos,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdTipoHabitacion, PrecioNoche, PrecioPersonaExtra)) FROM hab.TipoHabitacion) AS HuellaTarifas,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdEmpleado, TipoSalario, MontoSalario)) FROM rh.Empleado) AS HuellaSalarios,
       (SELECT CHECKSUM_AGG(CHECKSUM(Clave, Valor)) FROM dbo.Parametro) AS HuellaParametros,
       (SELECT CHECKSUM_AGG(CHECKSUM(IdProducto, Precio)) FROM coc.ProductoMenu) AS HuellaPrecios
INTO #Control012;
IF OBJECT_ID('tempdb..#Parametros012') IS NOT NULL DROP TABLE #Parametros012;
SELECT Clave INTO #Parametros012 FROM dbo.Parametro;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   1. ESQUEMA adm Y FUNCIONES DE APOYO
   ===================================================================================== */
IF SCHEMA_ID('adm') IS NULL EXEC (N'CREATE SCHEMA adm');  -- aprobaciones y configuración general
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Hora local de Costa Rica (Azure SQL trabaja en UTC). Solo se usa para comparar horarios de servicio
CREATE OR ALTER FUNCTION dbo.fn_AhoraCostaRica() RETURNS DATETIME2(0)
AS
BEGIN
    RETURN CAST(SYSDATETIMEOFFSET() AT TIME ZONE 'Central America Standard Time' AS DATETIME2(0));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Jefe General = algún rol activo con NivelAutoridad >= 100 (hoy solo JEFE)
CREATE OR ALTER FUNCTION adm.fn_EsJefe(@IdUsuario INT) RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1 FROM seg.Usuario u
               JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario
               JOIN seg.Rol r ON r.IdRol = ur.IdRol AND r.Activo = 1
               WHERE u.IdUsuario = @IdUsuario AND u.Activo = 1 AND r.NivelAutoridad >= 100)
        RETURN 1;
    RETURN 0;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   2. PARÁMETROS: categoría, sensibilidad y rangos (los valores actuales NO cambian)
   ===================================================================================== */
IF COL_LENGTH('dbo.Parametro', 'Categoria') IS NULL
    ALTER TABLE dbo.Parametro ADD
        Categoria   VARCHAR(20) COLLATE Modern_Spanish_CI_AS   NULL,
        Sensible    BIT           NOT NULL CONSTRAINT DF_Parametro_Sensible DEFAULT 0,
        ValorMinimo DECIMAL(18,4) NULL,
        ValorMaximo DECIMAL(18,4) NULL;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('dbo.CK_Parametro_Categoria', 'C') IS NULL
    ALTER TABLE dbo.Parametro ADD
        CONSTRAINT CK_Parametro_Categoria CHECK (Categoria IS NULL OR Categoria IN
            ('RESERVAS','ABONOS','IMPUESTOS','SEGURIDAD','COCINA','PLANILLA','CORREO','APROBACIONES','COTIZACIONES')),
        CONSTRAINT CK_Parametro_Rango CHECK (ValorMinimo IS NULL OR ValorMaximo IS NULL OR ValorMinimo <= ValorMaximo);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Parámetros nuevos (solo si faltan)
INSERT dbo.Parametro(Clave, Valor, Descripcion)
SELECT v.Clave, v.Valor, v.Descripcion
FROM (VALUES ('PCT_CAMBIO_TARIFA_APROBACION', 15, '% de cambio de una tarifa o precio a partir del cual se requiere aprobación del Jefe General'),
             ('DIAS_VIGENCIA_COTIZACION',      7, 'Días de vigencia de una cotización (nunca más allá de la fecha de entrada)')) v(Clave, Valor, Descripcion)
WHERE NOT EXISTS (SELECT 1 FROM dbo.Parametro p WHERE p.Clave = v.Clave);

-- Metadatos para Configuración general: categoría, si el cambio requiere aprobación y rango permitido
UPDATE p SET Categoria = m.Categoria, Sensible = m.Sensible, ValorMinimo = m.Minimo, ValorMaximo = m.Maximo
FROM dbo.Parametro p
JOIN (VALUES
    ('MIN_NOCHES_RESERVA',              'RESERVAS',     0,    1,   30),
    ('DIAS_MAX_ANTICIPACION_RESERVA',   'RESERVAS',     0,    1,  730),
    ('MIN_EXPIRA_PENDIENTE',            'RESERVAS',     0,    5, 1440),
    ('SEG_ESPERA_DISPONIBILIDAD',       'RESERVAS',     0,    1,   60),
    ('HORA_CHECKIN',                    'RESERVAS',     0,    0,   23),
    ('HORA_CHECKOUT',                   'RESERVAS',     0,    0,   23),
    ('ESTADIAS_CLIENTE_FRECUENTE',      'RESERVAS',     1,    1,  100),
    ('PCT_DESC_PENALIZACION_FRECUENTE', 'RESERVAS',     1,    0,  100),
    ('PCT_PENALIZACION_NO_SHOW',        'RESERVAS',     1,    0,  100),
    ('PCT_ANTICIPO',                    'ABONOS',       1,    0,  100),
    ('CANTIDAD_MAX_ABONOS',             'ABONOS',       1,    1,   12),
    ('PCT_ABONO_MINIMO',                'ABONOS',       1,    0,  100),
    ('DIAS_MIN_ENTRE_ABONOS',           'ABONOS',       0,    0,   60),
    ('DIAS_LIMITE_SALDO',               'ABONOS',       1,    0,   60),
    ('PCT_IVA',                         'IMPUESTOS',    1,    0,  100),
    ('PCT_SERVICIO',                    'IMPUESTOS',    1,    0,  100),
    ('MAX_INTENTOS_LOGIN',              'SEGURIDAD',    1,    3,   20),
    ('MIN_BLOQUEO_LOGIN',               'SEGURIDAD',    1,    1, 1440),
    ('MAX_INTENTOS_IP',                 'SEGURIDAD',    1,    5,  200),
    ('MIN_VENTANA_INTENTOS_IP',         'SEGURIDAD',    1,    1, 1440),
    ('DIAS_VIGENCIA_REFRESH_TOKEN',     'SEGURIDAD',    1,    1,   30),
    ('MIN_VIGENCIA_RECUPERACION',       'SEGURIDAD',    1,    5,  1440),
    ('MAX_RECUPERACIONES_HORA',         'SEGURIDAD',    1,    1,   20),
    ('MIN_EMPAQUE',                     'COCINA',       0,    0,  120),
    ('MIN_ENTREGA',                     'COCINA',       0,    0,  120),
    ('MIN_POR_PEDIDO_EN_COLA',          'COCINA',       0,    0,   60),
    ('PCT_CCSS_OBRERO',                 'PLANILLA',     1,    0,  100),
    ('FACTOR_HORA_EXTRA',               'PLANILLA',     1,    1,    5),
    ('HORAS_MES_SALARIO',               'PLANILLA',     1,   1,   400),
    ('MAX_INTENTOS_CORREO',             'CORREO',       0,    1,   10),
    ('PCT_CAMBIO_TARIFA_APROBACION',    'APROBACIONES', 1,    1,  100),
    ('DIAS_VIGENCIA_COTIZACION',        'COTIZACIONES', 0,    1,   90)
) m(Clave, Categoria, Sensible, Minimo, Maximo) ON m.Clave = p.Clave
WHERE p.Categoria IS NULL;
-- Un parámetro desconocido se trata como sensible: su cambio pasa por el Jefe General
UPDATE dbo.Parametro SET Sensible = 1 WHERE Categoria IS NULL AND Sensible = 0;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- ¿El cambio de precio supera el porcentaje permitido? (de 0 a un valor positivo también requiere aprobación)
CREATE OR ALTER FUNCTION adm.fn_RequiereAprobacionPrecio(@Anterior DECIMAL(12,2), @Nuevo DECIMAL(12,2)) RETURNS BIT
AS
BEGIN
    DECLARE @Pct DECIMAL(18,4) = ISNULL(dbo.fn_Param('PCT_CAMBIO_TARIFA_APROBACION'), 15);
    IF @Anterior IS NULL OR @Nuevo IS NULL OR @Anterior = @Nuevo RETURN 0;
    IF @Anterior = 0 RETURN 1;
    RETURN IIF(ABS(@Nuevo - @Anterior) * 100 > @Anterior * @Pct, 1, 0);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   3. CONFIGURACIÓN GENERAL: datos del hotel, horarios y preferencias de notificación
   ===================================================================================== */
IF OBJECT_ID('adm.InformacionHotel', 'U') IS NULL
    CREATE TABLE adm.InformacionHotel(
        IdInformacion     TINYINT NOT NULL CONSTRAINT PK_InformacionHotel PRIMARY KEY
                          CONSTRAINT DF_InformacionHotel_Id DEFAULT 1 CONSTRAINT CK_InformacionHotel_Unica CHECK (IdInformacion = 1),
        NombreHotel       VARCHAR(100) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Telefono          VARCHAR(20) COLLATE Modern_Spanish_CI_AS  NULL,
        Correo            VARCHAR(150) COLLATE Modern_Spanish_CI_AS NULL CONSTRAINT CK_InformacionHotel_Correo CHECK (Correo IS NULL OR Correo LIKE '%_@_%._%'),
        Direccion         VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        LogoArchivo       VARCHAR(100) COLLATE Modern_Spanish_CI_AS NULL,          -- nombre del archivo en el almacén de la API (nunca una ruta del cliente)
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_InformacionHotel_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_InformacionHotel_Usuario REFERENCES seg.Usuario(IdUsuario),
        RowVer            ROWVERSION);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Sin fila (o Activo = 0) el servicio no tiene restricción de horario. Cierre < apertura = cruza la medianoche
IF OBJECT_ID('adm.HorarioServicio', 'U') IS NULL
    CREATE TABLE adm.HorarioServicio(
        IdHorario         INT IDENTITY(1,1) CONSTRAINT PK_HorarioServicio PRIMARY KEY,
        Servicio          VARCHAR(20) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT UQ_HorarioServicio UNIQUE
                          CONSTRAINT CK_HorarioServicio_Servicio CHECK (Servicio IN
                              ('RESTAURANTE','COCTELERIA','SERVICIO_HABITACION','PISCINA','PARQUEO','RECEPCION')),
        HoraApertura      TIME(0) NOT NULL,
        HoraCierre        TIME(0) NOT NULL,
        Activo            BIT NOT NULL CONSTRAINT DF_HorarioServicio_Activo DEFAULT 1,
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_HorarioServicio_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_HorarioServicio_Usuario REFERENCES seg.Usuario(IdUsuario),
        CONSTRAINT CK_HorarioServicio_Horas CHECK (HoraApertura <> HoraCierre));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tipos de correo que el hotel decidió no enviar (los de seguridad y facturación no se pueden apagar)
IF OBJECT_ID('adm.PreferenciaNotificacion', 'U') IS NULL
    CREATE TABLE adm.PreferenciaNotificacion(
        Tipo              VARCHAR(30) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT PK_PreferenciaNotificacion PRIMARY KEY
                          CONSTRAINT CK_PreferenciaNotificacion_Tipo CHECK (Tipo IN
                              ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO')),
        Activa            BIT NOT NULL,
        FechaModificacion DATETIME2(0) NOT NULL CONSTRAINT DF_PreferenciaNotificacion_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor     INT NULL CONSTRAINT FK_PreferenciaNotificacion_Usuario REFERENCES seg.Usuario(IdUsuario));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Correos de un tipo desactivado quedan registrados como OMITIDO (no se envían ni se pierden)
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE name = 'CK_ColaCorreo_Estado' AND definition LIKE '%OMITIDO%')
BEGIN
    IF OBJECT_ID('dbo.CK_ColaCorreo_Estado', 'C') IS NOT NULL ALTER TABLE dbo.ColaCorreo DROP CONSTRAINT CK_ColaCorreo_Estado;
    ALTER TABLE dbo.ColaCorreo WITH CHECK ADD CONSTRAINT CK_ColaCorreo_Estado CHECK (Estado IN ('PENDIENTE','ENVIADO','ERROR','OMITIDO'));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER dbo.trg_ColaCorreo_Preferencias ON dbo.ColaCorreo AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE c SET Estado = 'OMITIDO', UltimoError = 'Tipo de correo desactivado en Configuración general'
    FROM dbo.ColaCorreo c
    JOIN inserted i ON i.IdCorreo = c.IdCorreo
    JOIN adm.PreferenciaNotificacion p ON p.Tipo = i.Tipo AND p.Activa = 0
    WHERE c.Estado = 'PENDIENTE';
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- ¿El servicio está abierto ahora (hora de Costa Rica)? Sin horario configurado siempre lo está
CREATE OR ALTER FUNCTION adm.fn_ServicioAbierto(@Servicio VARCHAR(20)) RETURNS BIT
AS
BEGIN
    DECLARE @Ahora TIME(0) = CAST(dbo.fn_AhoraCostaRica() AS TIME(0)), @Abre TIME(0), @Cierra TIME(0);
    SELECT @Abre = HoraApertura, @Cierra = HoraCierre FROM adm.HorarioServicio WHERE Servicio = @Servicio AND Activo = 1;
    IF @Abre IS NULL RETURN 1;
    IF @Abre < @Cierra RETURN IIF(@Ahora >= @Abre AND @Ahora < @Cierra, 1, 0);
    RETURN IIF(@Ahora >= @Abre OR @Ahora < @Cierra, 1, 0);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   4. MÓDULOS, ROLES Y PERMISOS NUEVOS (no se modifica ninguna fila existente de seg.RolModulo)
   ===================================================================================== */
INSERT seg.Modulo(Codigo, Nombre)
SELECT v.Codigo, v.Nombre
FROM (VALUES ('PARQUEO', 'Parqueo'), ('LIMPIEZA', 'Limpieza'), ('MANTENIMIENTO', 'Mantenimiento'),
             ('COCTELERIA', 'Coctelería'), ('APROBACIONES', 'Aprobaciones'),
             ('CONFIGURACION', 'Configuración general'), ('COTIZACIONES', 'Cotizaciones')) v(Codigo, Nombre)
WHERE NOT EXISTS (SELECT 1 FROM seg.Modulo m WHERE m.Codigo = v.Codigo);

-- seg.Rol puede no tener Ambito en bases antiguas (igual que en 005)
DECLARE @roles TABLE (Codigo VARCHAR(30) COLLATE Modern_Spanish_CI_AS, Nombre VARCHAR(60) COLLATE Modern_Spanish_CI_AS);
INSERT @roles VALUES ('PARQUEO', 'Encargado de parqueo'), ('CAMARISTA', 'Camarista'),
                     ('MANTENIMIENTO', 'Mantenimiento'), ('BARTENDER', 'Bartender');
DECLARE @c VARCHAR(30), @n VARCHAR(60), @sql NVARCHAR(500);
DECLARE r CURSOR LOCAL FAST_FORWARD FOR SELECT Codigo, Nombre FROM @roles r WHERE NOT EXISTS (SELECT 1 FROM seg.Rol x WHERE x.Codigo = r.Codigo);
OPEN r;
FETCH NEXT FROM r INTO @c, @n;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = IIF(COL_LENGTH('seg.Rol', 'Ambito') IS NOT NULL,
                   N'INSERT seg.Rol(Codigo, Nombre, Ambito, NivelAutoridad) VALUES (@c, @n, ''SISTEMA'', 0)',
                   N'INSERT seg.Rol(Codigo, Nombre, NivelAutoridad) VALUES (@c, @n, 0)');
    EXEC sys.sp_executesql @sql, N'@c VARCHAR(30), @n VARCHAR(60)', @c, @n;
    FETCH NEXT FROM r INTO @c, @n;
END
CLOSE r; DEALLOCATE r;

-- Ver, Crear, Editar (operar), Anular (configurar/autorizar)
INSERT seg.RolModulo(IdRol, IdModulo, PuedeVer, PuedeCrear, PuedeEditar, PuedeAnular)
SELECT r.IdRol, m.IdModulo, v.V, v.C, v.E, v.A
FROM (VALUES
    ('JEFE','PARQUEO',1,1,1,1), ('JEFE','LIMPIEZA',1,1,1,1), ('JEFE','MANTENIMIENTO',1,1,1,1), ('JEFE','COCTELERIA',1,1,1,1),
    ('JEFE','APROBACIONES',1,1,1,1), ('JEFE','CONFIGURACION',1,1,1,1), ('JEFE','COTIZACIONES',1,1,1,1),
    ('ADMIN','PARQUEO',1,1,1,1), ('ADMIN','LIMPIEZA',1,1,1,1), ('ADMIN','MANTENIMIENTO',1,1,1,1), ('ADMIN','COCTELERIA',1,1,1,1),
    ('ADMIN','APROBACIONES',1,1,0,0), ('ADMIN','CONFIGURACION',1,0,1,0), ('ADMIN','COTIZACIONES',1,1,1,1),
    ('RECEPCIONISTA','PARQUEO',1,0,0,0), ('RECEPCIONISTA','LIMPIEZA',1,0,0,0), ('RECEPCIONISTA','MANTENIMIENTO',1,1,0,0),
    ('RECEPCIONISTA','COTIZACIONES',1,1,1,0),
    ('PARQUEO','PARQUEO',1,1,1,0),
    ('CAMARISTA','LIMPIEZA',1,0,1,0), ('CAMARISTA','MANTENIMIENTO',1,1,0,0),
    ('MANTENIMIENTO','MANTENIMIENTO',1,1,1,0),
    ('BARTENDER','COCTELERIA',1,0,1,0),
    ('MESERO','COCTELERIA',1,1,0,0)
) v(Rol, Modulo, V, C, E, A)
JOIN seg.Rol r ON r.Codigo = v.Rol
JOIN seg.Modulo m ON m.Codigo = v.Modulo
WHERE NOT EXISTS (SELECT 1 FROM seg.RolModulo x WHERE x.IdRol = r.IdRol AND x.IdModulo = m.IdModulo);

-- Puestos: los que existían sin rol del sistema reciben el suyo; se agregan los que faltan
UPDATE p SET IdRol = r.IdRol
FROM rh.Puesto p JOIN seg.Rol r ON r.Codigo = CASE p.Nombre WHEN 'Camarista' THEN 'CAMARISTA' WHEN 'Mantenimiento' THEN 'MANTENIMIENTO' END
WHERE p.IdRol IS NULL;
INSERT rh.Puesto(Nombre, IdRol)
SELECT v.Nombre, r.IdRol
FROM (VALUES ('Encargado de parqueo', 'PARQUEO'), ('Bartender', 'BARTENDER')) v(Nombre, Rol)
JOIN seg.Rol r ON r.Codigo = v.Rol
WHERE NOT EXISTS (SELECT 1 FROM rh.Puesto p WHERE p.Nombre = v.Nombre);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   5. PARQUEO (esquema hab: instalaciones del hotel). El precio va incluido en la tarifa de la
   habitación: aquí no hay cobros. "Ocupado" se deduce de la estancia abierta; dos índices únicos
   filtrados impiden, aun con varios empleados a la vez, asignar un espacio ocupado o registrar dos
   veces el mismo vehículo
   ===================================================================================== */
IF OBJECT_ID('hab.EspacioParqueo', 'U') IS NULL
    CREATE TABLE hab.EspacioParqueo(
        IdEspacio     INT IDENTITY(1,1) CONSTRAINT PK_EspacioParqueo PRIMARY KEY,
        Codigo        VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT UQ_EspacioParqueo_Codigo UNIQUE,
        Zona          VARCHAR(40) COLLATE Modern_Spanish_CI_AS NULL,
        Tipo          VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_EspacioParqueo_Tipo DEFAULT 'GENERAL'
                      CONSTRAINT CK_EspacioParqueo_Tipo CHECK (Tipo IN ('GENERAL','MOTOCICLETA','PREFERENCIAL')),
        Activo        BIT NOT NULL CONSTRAINT DF_EspacioParqueo_Activo DEFAULT 1,
        FechaCreacion DATETIME2(0) NOT NULL CONSTRAINT DF_EspacioParqueo_Fecha DEFAULT SYSDATETIME(),
        RowVer        ROWVERSION,
        CONSTRAINT CK_EspacioParqueo_Codigo CHECK (LEN(Codigo) >= 1 AND Codigo NOT LIKE '%[^A-Z0-9-]%'));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.EstanciaParqueo', 'U') IS NULL
BEGIN
    CREATE TABLE hab.EstanciaParqueo(
        IdEstancia          INT IDENTITY(1,1) CONSTRAINT PK_EstanciaParqueo PRIMARY KEY,
        IdEspacio           INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Espacio REFERENCES hab.EspacioParqueo(IdEspacio),
        IdReserva           INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Reserva REFERENCES res.Reserva(IdReserva),
        Placa               VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL,
        TipoVehiculo        VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_EstanciaParqueo_TipoVehiculo
                            CHECK (TipoVehiculo IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')),
        Observaciones       VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        FechaEntrada        DATETIME2(0) NOT NULL CONSTRAINT DF_EstanciaParqueo_Entrada DEFAULT SYSDATETIME(),
        FechaSalida         DATETIME2(0) NULL,
        RegistradoPor       INT NOT NULL CONSTRAINT FK_EstanciaParqueo_Registro REFERENCES seg.Usuario(IdUsuario),
        SalidaRegistradaPor INT NULL CONSTRAINT FK_EstanciaParqueo_Salida REFERENCES seg.Usuario(IdUsuario),
        RowVer              ROWVERSION,
        CONSTRAINT CK_EstanciaParqueo_Placa  CHECK (LEN(Placa) >= 2 AND Placa NOT LIKE '%[^A-Z0-9]%'),
        CONSTRAINT CK_EstanciaParqueo_Fechas CHECK (FechaSalida IS NULL OR FechaSalida >= FechaEntrada),
        CONSTRAINT CK_EstanciaParqueo_Salida CHECK ((FechaSalida IS NULL AND SalidaRegistradaPor IS NULL)
                                                 OR (FechaSalida IS NOT NULL AND SalidaRegistradaPor IS NOT NULL)));
    CREATE UNIQUE INDEX UX_EstanciaParqueo_EspacioOcupado ON hab.EstanciaParqueo(IdEspacio) WHERE FechaSalida IS NULL;
    CREATE UNIQUE INDEX UX_EstanciaParqueo_PlacaDentro ON hab.EstanciaParqueo(Placa) WHERE FechaSalida IS NULL;
    CREATE INDEX IX_EstanciaParqueo_Reserva ON hab.EstanciaParqueo(IdReserva);
    CREATE INDEX IX_EstanciaParqueo_Entrada ON hab.EstanciaParqueo(FechaEntrada);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.IncidenteParqueo', 'U') IS NULL
BEGIN
    CREATE TABLE hab.IncidenteParqueo(
        IdIncidente    INT IDENTITY(1,1) CONSTRAINT PK_IncidenteParqueo PRIMARY KEY,
        IdEspacio      INT NOT NULL CONSTRAINT FK_IncidenteParqueo_Espacio REFERENCES hab.EspacioParqueo(IdEspacio),
        IdEstancia     INT NULL CONSTRAINT FK_IncidenteParqueo_Estancia REFERENCES hab.EstanciaParqueo(IdEstancia),
        Tipo           VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_IncidenteParqueo_Tipo CHECK (Tipo IN ('DANO','ROBO','ACCIDENTE','OBSTRUCCION','OTRO')),
        Descripcion    VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        FechaIncidente DATETIME2(0) NOT NULL CONSTRAINT DF_IncidenteParqueo_Fecha DEFAULT SYSDATETIME(),
        RegistradoPor  INT NOT NULL CONSTRAINT FK_IncidenteParqueo_Usuario REFERENCES seg.Usuario(IdUsuario));
    CREATE INDEX IX_IncidenteParqueo_Fecha ON hab.IncidenteParqueo(FechaIncidente);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Placa normalizada: mayúsculas, sin espacios ni guiones (BCD-123 = bcd 123)
CREATE OR ALTER FUNCTION hab.fn_NormalizarPlaca(@Placa VARCHAR(20)) RETURNS VARCHAR(20)
AS
BEGIN
    RETURN UPPER(REPLACE(REPLACE(LTRIM(RTRIM(@Placa)), ' ', ''), '-', ''));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Espacios: crearlos y configurarlos es tarea administrativa (PARQUEO:A)
CREATE OR ALTER PROCEDURE hab.sp_GuardarEspacioParqueo
    @IdEspacio INT = NULL, @Codigo VARCHAR(10), @Zona VARCHAR(40) = NULL, @Tipo VARCHAR(12) = 'GENERAL',
    @Activo BIT = 1, @IdUsuario INT, @IdEspacioGuardado INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'A';
    SET @Codigo = UPPER(LTRIM(RTRIM(@Codigo)));
    SET @Zona = NULLIF(LTRIM(RTRIM(@Zona)), '');
    IF @Codigo IS NULL OR @Codigo = '' THROW 50207, N'Indique el código del espacio.', 1;
    BEGIN TRY
        BEGIN TRAN;
        IF @IdEspacio IS NULL
        BEGIN
            INSERT hab.EspacioParqueo(Codigo, Zona, Tipo, Activo) VALUES (@Codigo, @Zona, @Tipo, @Activo);
            SET @IdEspacioGuardado = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio)
                THROW 50200, N'El espacio de parqueo no existe.', 1;
            IF @Activo = 0 AND EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
                THROW 50203, N'El espacio está ocupado: registre la salida del vehículo antes de desactivarlo.', 1;
            IF @Tipo = 'MOTOCICLETA' AND EXISTS (SELECT 1 FROM hab.EstanciaParqueo
                                                 WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL AND TipoVehiculo <> 'MOTOCICLETA')
                THROW 50208, N'El vehículo estacionado no es una motocicleta.', 1;
            UPDATE hab.EspacioParqueo SET Codigo = @Codigo, Zona = @Zona, Tipo = @Tipo, Activo = @Activo WHERE IdEspacio = @IdEspacio;
            SET @IdEspacioGuardado = @IdEspacio;
        END
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Llega un huésped con vehículo: se asigna un espacio libre. La fecha y hora de entrada las pone la BD
CREATE OR ALTER PROCEDURE hab.sp_RegistrarEntradaParqueo
    @IdEspacio INT, @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12),
    @Observaciones VARCHAR(300) = NULL, @IdUsuario INT, @IdEstancia INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @EstadoReserva VARCHAR(12);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF adm.fn_ServicioAbierto('PARQUEO') = 0
        THROW 50210, N'El parqueo está fuera de su horario de funcionamiento.', 1;
    SELECT @EstadoReserva = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @EstadoReserva IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @EstadoReserva NOT IN ('CONFIRMADA','CHECKIN')
        THROW 50211, N'El parqueo es para huéspedes con una reservación confirmada o en estadía.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA'
            THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'Ese vehículo ya está registrado dentro del parqueo.', 1;
        INSERT hab.EstanciaParqueo(IdEspacio, IdReserva, Placa, TipoVehiculo, Observaciones, RegistradoPor)
        VALUES (@IdEspacio, @IdReserva, @Placa, @TipoVehiculo, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
        SET @IdEstancia = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Salida: el espacio queda libre en ese mismo momento
CREATE OR ALTER PROCEDURE hab.sp_RegistrarSalidaParqueo @IdEstancia INT, @Observaciones VARCHAR(300) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'E';
    SET @Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), '');
    UPDATE hab.EstanciaParqueo
    SET FechaSalida = SYSDATETIME(), SalidaRegistradaPor = @IdUsuario,
        Observaciones = LEFT(CASE WHEN @Observaciones IS NULL THEN Observaciones
                                  WHEN Observaciones IS NULL THEN @Observaciones
                                  ELSE CONCAT(Observaciones, ' | Salida: ', @Observaciones) END, 300)
    WHERE IdEstancia = @IdEstancia AND FechaSalida IS NULL;
    IF @@ROWCOUNT = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdEstancia = @IdEstancia)
            THROW 50206, N'La salida de ese vehículo ya fue registrada.', 1;
        THROW 50205, N'El registro de parqueo no existe.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Cambiar el vehículo de espacio sin registrar salida
CREATE OR ALTER PROCEDURE hab.sp_ReasignarEspacioParqueo @IdEstancia INT, @IdEspacioNuevo INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @TipoVehiculo VARCHAR(12), @Actual INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Actual = IdEspacio, @TipoVehiculo = TipoVehiculo
        FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEstancia = @IdEstancia AND FechaSalida IS NULL;
        IF @Actual IS NULL THROW 50205, N'El vehículo no está dentro del parqueo.', 1;
        IF @Actual = @IdEspacioNuevo THROW 50212, N'El vehículo ya está en ese espacio.', 1;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacioNuevo;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA' THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacioNuevo AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        UPDATE hab.EstanciaParqueo SET IdEspacio = @IdEspacioNuevo WHERE IdEstancia = @IdEstancia;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_ReportarIncidenteParqueo
    @IdEspacio INT = NULL, @IdEstancia INT = NULL, @Tipo VARCHAR(12), @Descripcion VARCHAR(500), @IdUsuario INT,
    @IdIncidente INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @EspacioEstancia INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    IF @Descripcion IS NULL THROW 50213, N'Describa el incidente.', 1;
    IF @IdEstancia IS NOT NULL
    BEGIN
        SELECT @EspacioEstancia = IdEspacio FROM hab.EstanciaParqueo WHERE IdEstancia = @IdEstancia;
        IF @EspacioEstancia IS NULL THROW 50205, N'El registro de parqueo no existe.', 1;
        IF @IdEspacio IS NOT NULL AND @IdEspacio <> @EspacioEstancia THROW 50214, N'El vehículo indicado no está en ese espacio.', 1;
        SET @IdEspacio = @EspacioEstancia;
    END
    IF @IdEspacio IS NULL OR NOT EXISTS (SELECT 1 FROM hab.EspacioParqueo WHERE IdEspacio = @IdEspacio)
        THROW 50200, N'El espacio de parqueo no existe.', 1;
    INSERT hab.IncidenteParqueo(IdEspacio, IdEstancia, Tipo, Descripcion, RegistradoPor)
    VALUES (@IdEspacio, @IdEstancia, @Tipo, @Descripcion, @IdUsuario);
    SET @IdIncidente = SCOPE_IDENTITY();
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelParqueo @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT COUNT(*) AS TotalEspacios,
           ISNULL(SUM(IIF(o.IdEstancia IS NOT NULL, 1, 0)), 0) AS Ocupados,
           ISNULL(SUM(IIF(o.IdEstancia IS NULL, 1, 0)), 0) AS Disponibles,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo WHERE FechaSalida IS NULL) AS VehiculosEstacionados,
           (SELECT COUNT(*) FROM hab.IncidenteParqueo WHERE FechaIncidente >= CAST(SYSDATETIME() AS DATE)) AS IncidentesHoy
    FROM hab.EspacioParqueo e
    OUTER APPLY (SELECT TOP (1) x.IdEstancia FROM hab.EstanciaParqueo x WHERE x.IdEspacio = e.IdEspacio AND x.FechaSalida IS NULL) o
    WHERE e.Activo = 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla principal: Espacio | Placa | Huésped | Habitación | Entrada | Estado
CREATE OR ALTER PROCEDURE hab.sp_ListarEspaciosParqueo @IdUsuario INT, @SoloDisponibles BIT = 0, @IncluirInactivos BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT e.IdEspacio, e.Codigo, e.Zona, e.Tipo, e.Activo,
           CASE WHEN e.Activo = 0 THEN 'INACTIVO' WHEN x.IdEstancia IS NOT NULL THEN 'OCUPADO' ELSE 'DISPONIBLE' END AS Estado,
           x.IdEstancia, x.Placa, x.TipoVehiculo, x.FechaEntrada, x.Observaciones,
           r.IdReserva, r.CodigoReserva, r.Estado AS EstadoReserva,
           IIF(pe.IdPersona IS NULL, NULL, CONCAT(pe.Nombre, ' ', pe.Apellidos)) AS Huesped, hb.Habitaciones
    FROM hab.EspacioParqueo e
    LEFT JOIN hab.EstanciaParqueo x ON x.IdEspacio = e.IdEspacio AND x.FechaSalida IS NULL
    LEFT JOIN res.Reserva r ON r.IdReserva = x.IdReserva
    LEFT JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado IN ('ACTIVA','FINALIZADA')) hb
    WHERE (@IncluirInactivos = 1 OR e.Activo = 1)
      AND (@SoloDisponibles = 0 OR (e.Activo = 1 AND x.IdEstancia IS NULL))
    ORDER BY e.Codigo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Historial de entradas y salidas (paginado)
CREATE OR ALTER PROCEDURE hab.sp_HistorialParqueo
    @IdUsuario INT, @Desde DATE = NULL, @Hasta DATE = NULL, @Placa VARCHAR(20) = NULL, @IdReserva INT = NULL,
    @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Placa = NULLIF(hab.fn_NormalizarPlaca(@Placa), '');
    SELECT COUNT(*) OVER () AS TotalFilas, x.IdEstancia, x.IdEspacio, e.Codigo AS Espacio, x.Placa, x.TipoVehiculo,
           x.FechaEntrada, x.FechaSalida, x.Observaciones, r.IdReserva, r.CodigoReserva,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped,
           CONCAT(pr.Nombre, ' ', pr.Apellidos) AS RegistradoPor,
           IIF(ps.IdPersona IS NULL, NULL, CONCAT(ps.Nombre, ' ', ps.Apellidos)) AS SalidaRegistradaPor
    FROM hab.EstanciaParqueo x
    JOIN hab.EspacioParqueo e ON e.IdEspacio = x.IdEspacio
    JOIN res.Reserva r ON r.IdReserva = x.IdReserva
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    JOIN dbo.Persona pr ON pr.IdPersona = x.RegistradoPor
    LEFT JOIN dbo.Persona ps ON ps.IdPersona = x.SalidaRegistradaPor
    WHERE (@Desde IS NULL OR x.FechaEntrada >= @Desde)
      AND (@Hasta IS NULL OR x.FechaEntrada < DATEADD(DAY, 1, @Hasta))
      AND (@Placa IS NULL OR x.Placa LIKE CONCAT('%', @Placa, '%'))
      AND (@IdReserva IS NULL OR x.IdReserva = @IdReserva)
    ORDER BY x.FechaEntrada DESC, x.IdEstancia DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_ListarIncidentesParqueo
    @IdUsuario INT, @Desde DATE = NULL, @Hasta DATE = NULL, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, i.IdIncidente, i.IdEspacio, e.Codigo AS Espacio, i.IdEstancia, x.Placa,
           i.Tipo, i.Descripcion, i.FechaIncidente, CONCAT(p.Nombre, ' ', p.Apellidos) AS RegistradoPor
    FROM hab.IncidenteParqueo i
    JOIN hab.EspacioParqueo e ON e.IdEspacio = i.IdEspacio
    LEFT JOIN hab.EstanciaParqueo x ON x.IdEstancia = i.IdEstancia
    JOIN dbo.Persona p ON p.IdPersona = i.RegistradoPor
    WHERE (@Desde IS NULL OR i.FechaIncidente >= @Desde)
      AND (@Hasta IS NULL OR i.FechaIncidente < DATEADD(DAY, 1, @Hasta))
    ORDER BY i.FechaIncidente DESC, i.IdIncidente DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Para el formulario: reservaciones confirmadas o en estadía (por código, nombre del huésped o habitación)
CREATE OR ALTER PROCEDURE hab.sp_BuscarReservasParqueo @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT TOP (30) r.IdReserva, r.CodigoReserva, r.Estado, r.FechaEntrada, r.FechaSalida,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, hb.Habitaciones,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo x WHERE x.IdReserva = r.IdReserva AND x.FechaSalida IS NULL) AS VehiculosDentro
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado = 'ACTIVA') hb
    WHERE r.Estado IN ('CONFIRMADA','CHECKIN')
      AND (@Texto IS NULL OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%')
           OR hb.Habitaciones LIKE CONCAT('%', @Texto, '%'))
    ORDER BY IIF(r.Estado = 'CHECKIN', 0, 1), r.FechaEntrada, r.IdReserva;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   6. MANTENIMIENTO: solicitudes con prioridad, técnico y bitácora de avances.
   MANTENIMIENTO = avería menor (la habitación se puede reservar a futuro, no entregar hoy);
   FUERA_SERVICIO = no se ofrece para reservar hasta que se autorice de nuevo (MANTENIMIENTO:A)
   ===================================================================================== */
IF OBJECT_ID('hab.SolicitudMantenimiento', 'U') IS NULL
BEGIN
    CREATE TABLE hab.SolicitudMantenimiento(
        IdSolicitud       INT IDENTITY(1,1) CONSTRAINT PK_SolicitudMantenimiento PRIMARY KEY,
        CodigoSolicitud   AS ('MAN-' + RIGHT('000000' + CAST(IdSolicitud AS VARCHAR(10)), 6)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        IdHabitacion      INT NULL CONSTRAINT FK_SolicitudMant_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
        Ubicacion         VARCHAR(100) COLLATE Modern_Spanish_CI_AS NULL,                -- áreas que no son habitaciones (piscina, lobby...)
        Descripcion       VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Prioridad         VARCHAR(8) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudMant_Prioridad DEFAULT 'MEDIA'
                          CONSTRAINT CK_SolicitudMant_Prioridad CHECK (Prioridad IN ('BAJA','MEDIA','ALTA','URGENTE')),
        Estado            VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudMant_Estado DEFAULT 'PENDIENTE'
                          CONSTRAINT CK_SolicitudMant_Estado CHECK (Estado IN ('PENDIENTE','EN_PROCESO','FINALIZADA','CANCELADA')),
        FueraDeServicio   BIT NOT NULL CONSTRAINT DF_SolicitudMant_FdS DEFAULT 0,
        IdTecnico         INT NULL CONSTRAINT FK_SolicitudMant_Tecnico REFERENCES rh.Empleado(IdEmpleado),
        IdSolicitudOrigen INT NULL CONSTRAINT FK_SolicitudMant_Origen REFERENCES hab.SolicitudMantenimiento(IdSolicitud),
        ReportadoPor      INT NOT NULL CONSTRAINT FK_SolicitudMant_Reporta REFERENCES seg.Usuario(IdUsuario),
        FechaReporte      DATETIME2(0) NOT NULL CONSTRAINT DF_SolicitudMant_Fecha DEFAULT SYSDATETIME(),
        FechaInicio       DATETIME2(0) NULL,
        FechaFin          DATETIME2(0) NULL,
        ResultadoFinal    VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        RowVer            ROWVERSION,
        CONSTRAINT CK_SolicitudMant_Lugar  CHECK (IdHabitacion IS NOT NULL OR Ubicacion IS NOT NULL),
        CONSTRAINT CK_SolicitudMant_FdS    CHECK (FueraDeServicio = 0 OR IdHabitacion IS NOT NULL),
        CONSTRAINT CK_SolicitudMant_Fechas CHECK ((Estado = 'PENDIENTE' AND FechaFin IS NULL)
                                               OR (Estado = 'EN_PROCESO' AND FechaInicio IS NOT NULL AND FechaFin IS NULL)
                                               OR (Estado IN ('FINALIZADA','CANCELADA') AND FechaFin IS NOT NULL)),
        CONSTRAINT CK_SolicitudMant_Final  CHECK (Estado <> 'FINALIZADA' OR ResultadoFinal IS NOT NULL));
    CREATE INDEX IX_SolicitudMant_Estado ON hab.SolicitudMantenimiento(Estado, Prioridad) INCLUDE (IdHabitacion);
    CREATE INDEX IX_SolicitudMant_Habitacion ON hab.SolicitudMantenimiento(IdHabitacion, Estado);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('hab.NotaMantenimiento', 'U') IS NULL
BEGIN
    CREATE TABLE hab.NotaMantenimiento(
        IdNota      INT IDENTITY(1,1) CONSTRAINT PK_NotaMantenimiento PRIMARY KEY,
        IdSolicitud INT NOT NULL CONSTRAINT FK_NotaMant_Solicitud REFERENCES hab.SolicitudMantenimiento(IdSolicitud),
        Texto       VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        IdUsuario   INT NOT NULL CONSTRAINT FK_NotaMant_Usuario REFERENCES seg.Usuario(IdUsuario),
        Fecha       DATETIME2(0) NOT NULL CONSTRAINT DF_NotaMant_Fecha DEFAULT SYSDATETIME());
    CREATE INDEX IX_NotaMant_Solicitud ON hab.NotaMantenimiento(IdSolicitud, Fecha);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- La puede crear una camarista, recepción o mantenimiento. Asignar técnico al crearla exige MANTENIMIENTO:E
CREATE OR ALTER PROCEDURE hab.sp_ReportarMantenimiento
    @IdHabitacion INT = NULL, @Ubicacion VARCHAR(100) = NULL, @Descripcion VARCHAR(500), @Prioridad VARCHAR(8) = 'MEDIA',
    @FueraDeServicio BIT = 0, @IdTecnico INT = NULL, @IdSolicitudOrigen INT = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'C';
    IF @IdTecnico IS NOT NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    SET @Ubicacion = NULLIF(LTRIM(RTRIM(@Ubicacion)), '');
    IF @Descripcion IS NULL THROW 50231, N'Describa el problema.', 1;
    IF @IdSolicitudOrigen IS NOT NULL
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitudOrigen)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        -- Sin lugar indicado, el problema adicional es en el mismo lugar que la solicitud de origen
        IF @IdHabitacion IS NULL AND @Ubicacion IS NULL
            SELECT @IdHabitacion = IdHabitacion, @Ubicacion = Ubicacion
            FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitudOrigen;
    END
    IF @IdHabitacion IS NULL AND @Ubicacion IS NULL THROW 50233, N'Indique la habitación o la ubicación del problema.', 1;
    IF @FueraDeServicio = 1 AND @IdHabitacion IS NULL THROW 50239, N'Solo una habitación puede quedar fuera de servicio.', 1;
    IF @IdTecnico IS NOT NULL AND NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    BEGIN TRY
        BEGIN TRAN;
        IF @IdHabitacion IS NOT NULL
        BEGIN
            SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
            IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
            IF @FueraDeServicio = 1 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                                WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
                THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
            IF @FueraDeServicio = 1 AND EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                                                WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
                THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
        END
        INSERT hab.SolicitudMantenimiento(IdHabitacion, Ubicacion, Descripcion, Prioridad, FueraDeServicio, IdTecnico,
                                          IdSolicitudOrigen, ReportadoPor)
        VALUES (@IdHabitacion, @Ubicacion, @Descripcion, @Prioridad, @FueraDeServicio, @IdTecnico, @IdSolicitudOrigen, @IdUsuario);
        SET @IdSolicitud = SCOPE_IDENTITY();
        -- Habitación libre -> MANTENIMIENTO (no se entrega hoy). Ocupada o en limpieza conserva su estado
        IF @IdHabitacion IS NOT NULL
            UPDATE hab.Habitacion
            SET Estado = CASE WHEN @FueraDeServicio = 1 THEN 'FUERA_SERVICIO' WHEN Estado = 'DISPONIBLE' THEN 'MANTENIMIENTO' ELSE Estado END
            WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_AsignarTecnicoMantenimiento @IdSolicitud INT, @IdTecnico INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    UPDATE hab.SolicitudMantenimiento SET IdTecnico = @IdTecnico
    WHERE IdSolicitud = @IdSolicitud AND Estado IN ('PENDIENTE','EN_PROCESO');
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud ya está cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Si no tenía técnico, queda asignada a quien inicia la reparación
CREATE OR ALTER PROCEDURE hab.sp_IniciarReparacion @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    UPDATE s SET Estado = 'EN_PROCESO', FechaInicio = SYSDATETIME(),
                 IdTecnico = ISNULL(s.IdTecnico, (SELECT e.IdEmpleado FROM rh.Empleado e WHERE e.IdEmpleado = @IdUsuario AND e.Activo = 1))
    FROM hab.SolicitudMantenimiento s
    WHERE s.IdSolicitud = @IdSolicitud AND s.Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud no está pendiente: otro usuario ya la inició o fue cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_RegistrarNotaMantenimiento @IdSolicitud INT, @Texto VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    IF @Texto IS NULL THROW 50240, N'Escriba la observación.', 1;
    SELECT @Estado = Estado FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud;
    IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','EN_PROCESO') THROW 50236, N'La solicitud ya está cerrada.', 1;
    INSERT hab.NotaMantenimiento(IdSolicitud, Texto, IdUsuario) VALUES (@IdSolicitud, @Texto, @IdUsuario);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Al cerrar la última solicitud abierta, una habitación en MANTENIMIENTO vuelve a DISPONIBLE.
-- FUERA_SERVICIO se conserva hasta que alguien con MANTENIMIENTO:A autorice su disponibilidad
CREATE OR ALTER PROCEDURE hab.sp_FinalizarReparacion @IdSolicitud INT, @Resultado VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdHab INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    SET @Resultado = NULLIF(LTRIM(RTRIM(@Resultado)), '');
    IF @Resultado IS NULL THROW 50240, N'Describa el trabajo realizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdHab = IdHabitacion, @Estado = Estado FROM hab.SolicitudMantenimiento WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        IF @Estado <> 'EN_PROCESO' THROW 50236, N'La reparación no está en proceso: iníciela primero.', 1;
        UPDATE hab.SolicitudMantenimiento SET Estado = 'FINALIZADA', FechaFin = SYSDATETIME(), ResultadoFinal = @Resultado
        WHERE IdSolicitud = @IdSolicitud;
        IF @IdHab IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                                              WHERE IdHabitacion = @IdHab AND Estado IN ('PENDIENTE','EN_PROCESO'))
            UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHab AND Estado = 'MANTENIMIENTO';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Reportes duplicados o hechos por error (administración)
CREATE OR ALTER PROCEDURE hab.sp_CancelarSolicitudMantenimiento @IdSolicitud INT, @Motivo VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdHab INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'A';
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50240, N'Indique el motivo de la cancelación.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdHab = IdHabitacion, @Estado = Estado FROM hab.SolicitudMantenimiento WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        IF @Estado NOT IN ('PENDIENTE','EN_PROCESO') THROW 50236, N'La solicitud ya está cerrada.', 1;
        UPDATE hab.SolicitudMantenimiento SET Estado = 'CANCELADA', FechaInicio = ISNULL(FechaInicio, SYSDATETIME()), FechaFin = SYSDATETIME()
        WHERE IdSolicitud = @IdSolicitud;
        INSERT hab.NotaMantenimiento(IdSolicitud, Texto, IdUsuario) VALUES (@IdSolicitud, CONCAT('Cancelada: ', LEFT(@Motivo, 488)), @IdUsuario);
        IF @IdHab IS NOT NULL AND NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                                              WHERE IdHabitacion = @IdHab AND Estado IN ('PENDIENTE','EN_PROCESO'))
            UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHab AND Estado = 'MANTENIMIENTO';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Autorizar de nuevo la disponibilidad de una habitación fuera de servicio o en mantenimiento
CREATE OR ALTER PROCEDURE hab.sp_AutorizarDisponibilidad @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'A';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
        IF @Estado NOT IN ('FUERA_SERVICIO','MANTENIMIENTO')
            THROW 50241, N'La habitación no está fuera de servicio ni en mantenimiento.', 1;
        IF EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdHabitacion = @IdHabitacion AND Estado IN ('PENDIENTE','EN_PROCESO'))
            THROW 50238, N'Hay solicitudes de mantenimiento abiertas para esta habitación: finalícelas o cancélelas primero.', 1;
        UPDATE hab.Habitacion SET Estado = 'DISPONIBLE' WHERE IdHabitacion = @IdHabitacion;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelMantenimiento @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'PENDIENTE') AS Pendientes,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'EN_PROCESO') AS EnProceso,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado = 'FINALIZADA'
                                                             AND FechaFin >= DATEADD(DAY, -30, CAST(SYSDATETIME() AS DATE))) AS Finalizadas30Dias,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento WHERE Estado IN ('PENDIENTE','EN_PROCESO') AND Prioridad = 'URGENTE') AS Urgentes,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'FUERA_SERVICIO') AS HabitacionesFueraServicio,
           (SELECT COUNT(*) FROM hab.Habitacion WHERE Activa = 1 AND Estado = 'MANTENIMIENTO') AS HabitacionesEnMantenimiento;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- @Estado admite varios separados por coma: PENDIENTE,EN_PROCESO
CREATE OR ALTER PROCEDURE hab.sp_ListarSolicitudesMantenimiento
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Prioridad VARCHAR(8) = NULL, @IdHabitacion INT = NULL,
    @SoloAsignadasAMi BIT = 0, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, s.IdSolicitud, s.CodigoSolicitud, s.IdHabitacion, h.Codigo AS Habitacion,
           COALESCE(s.Ubicacion, CONCAT('Habitación ', h.Codigo)) AS Ubicacion, s.Descripcion, s.Prioridad, s.Estado,
           s.FueraDeServicio, h.Estado AS EstadoHabitacion, s.IdTecnico,
           IIF(t.IdPersona IS NULL, NULL, CONCAT(t.Nombre, ' ', t.Apellidos)) AS Tecnico,
           CONCAT(r.Nombre, ' ', r.Apellidos) AS ReportadoPor, s.FechaReporte, s.FechaInicio, s.FechaFin, s.IdSolicitudOrigen
    FROM hab.SolicitudMantenimiento s
    LEFT JOIN hab.Habitacion h ON h.IdHabitacion = s.IdHabitacion
    LEFT JOIN dbo.Persona t ON t.IdPersona = s.IdTecnico
    JOIN dbo.Persona r ON r.IdPersona = s.ReportadoPor
    WHERE (@Estado IS NULL OR s.Estado IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Prioridad IS NULL OR s.Prioridad = @Prioridad)
      AND (@IdHabitacion IS NULL OR s.IdHabitacion = @IdHabitacion)
      AND (@SoloAsignadasAMi = 0 OR s.IdTecnico = @IdUsuario)
    ORDER BY CASE s.Estado WHEN 'EN_PROCESO' THEN 0 WHEN 'PENDIENTE' THEN 1 ELSE 2 END,
             CASE s.Prioridad WHEN 'URGENTE' THEN 0 WHEN 'ALTA' THEN 1 WHEN 'MEDIA' THEN 2 ELSE 3 END,
             s.FechaReporte DESC, s.IdSolicitud DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle: la solicitud y sus observaciones (dos resultados)
CREATE OR ALTER PROCEDURE hab.sp_ObtenerSolicitudMantenimiento @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
        THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
    SELECT s.IdSolicitud, s.CodigoSolicitud, s.IdHabitacion, h.Codigo AS Habitacion,
           COALESCE(s.Ubicacion, CONCAT('Habitación ', h.Codigo)) AS Ubicacion, s.Descripcion, s.Prioridad, s.Estado,
           s.FueraDeServicio, h.Estado AS EstadoHabitacion, s.IdTecnico,
           IIF(t.IdPersona IS NULL, NULL, CONCAT(t.Nombre, ' ', t.Apellidos)) AS Tecnico,
           CONCAT(r.Nombre, ' ', r.Apellidos) AS ReportadoPor, s.FechaReporte, s.FechaInicio, s.FechaFin,
           s.ResultadoFinal, s.IdSolicitudOrigen, o.CodigoSolicitud AS CodigoSolicitudOrigen
    FROM hab.SolicitudMantenimiento s
    LEFT JOIN hab.Habitacion h ON h.IdHabitacion = s.IdHabitacion
    LEFT JOIN dbo.Persona t ON t.IdPersona = s.IdTecnico
    JOIN dbo.Persona r ON r.IdPersona = s.ReportadoPor
    LEFT JOIN hab.SolicitudMantenimiento o ON o.IdSolicitud = s.IdSolicitudOrigen
    WHERE s.IdSolicitud = @IdSolicitud;
    SELECT n.IdNota, n.Texto, n.Fecha, CONCAT(p.Nombre, ' ', p.Apellidos) AS Usuario
    FROM hab.NotaMantenimiento n JOIN dbo.Persona p ON p.IdPersona = n.IdUsuario
    WHERE n.IdSolicitud = @IdSolicitud
    ORDER BY n.Fecha, n.IdNota;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Empleados activos con el rol MANTENIMIENTO (para asignar técnico)
CREATE OR ALTER PROCEDURE hab.sp_ListarTecnicosMantenimiento @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'V';
    SELECT e.IdEmpleado, CONCAT(p.Nombre, ' ', p.Apellidos) AS Nombre,
           (SELECT COUNT(*) FROM hab.SolicitudMantenimiento s WHERE s.IdTecnico = e.IdEmpleado AND s.Estado IN ('PENDIENTE','EN_PROCESO')) AS SolicitudesAbiertas
    FROM rh.Empleado e
    JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado
    WHERE e.Activo = 1
      AND EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                  WHERE ur.IdUsuario = e.IdEmpleado AND r.Codigo = 'MANTENIMIENTO' AND r.Activo = 1)
    ORDER BY p.Nombre, p.Apellidos;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO el bloque marcado 012.)
-- Salir de FUERA_SERVICIO es autorizar de nuevo la disponibilidad: exige HABITACIONES:A y que no queden
-- solicitudes de mantenimiento abiertas que la dejaron fuera de servicio
CREATE OR ALTER PROCEDURE hab.sp_CambiarEstadoHabitacion @IdHabitacion INT, @Estado VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    IF @Estado = 'OCUPADA' THROW 50047, N'El estado OCUPADA solo lo asigna el check-in.', 1;
    -- 012 (inicio)
    IF @Estado <> 'FUERA_SERVICIO' AND EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion AND Estado = 'FUERA_SERVICIO')
    BEGIN
        EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'A';
        IF EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento
                   WHERE IdHabitacion = @IdHabitacion AND FueraDeServicio = 1 AND Estado IN ('PENDIENTE','EN_PROCESO'))
            THROW 50238, N'Hay solicitudes de mantenimiento abiertas para esta habitación: finalícelas o cancélelas primero.', 1;
    END
    -- 012 (fin)
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado = 'CHECKIN')
        THROW 50048, N'La habitación tiene un huésped hospedado: haga el cambio de habitación o el check-out primero.', 1;
    IF @Estado = 'FUERA_SERVICIO' AND EXISTS (
               SELECT 1 FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE lin.IdHabitacion = @IdHabitacion AND lin.Estado = 'ACTIVA' AND r.Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50049, N'Hay reservaciones futuras en esta habitación: reubíquelas antes de ponerla fuera de servicio.', 1;
    UPDATE hab.Habitacion SET Estado = @Estado WHERE IdHabitacion = @IdHabitacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   7. LIMPIEZA: quién limpia cada habitación y cuándo. "Pendiente" = Estado LIMPIEZA sin limpieza
   en curso (el check-out ya deja la habitación en LIMPIEZA). Una sola limpieza en curso por habitación
   ===================================================================================== */
IF OBJECT_ID('hab.Limpieza', 'U') IS NULL
BEGIN
    CREATE TABLE hab.Limpieza(
        IdLimpieza    INT IDENTITY(1,1) CONSTRAINT PK_Limpieza PRIMARY KEY,
        IdHabitacion  INT NOT NULL CONSTRAINT FK_Limpieza_Habitacion REFERENCES hab.Habitacion(IdHabitacion),
        IdEmpleado    INT NOT NULL CONSTRAINT FK_Limpieza_Empleado REFERENCES rh.Empleado(IdEmpleado),
        Estado        VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Limpieza_Estado DEFAULT 'EN_PROCESO'
                      CONSTRAINT CK_Limpieza_Estado CHECK (Estado IN ('EN_PROCESO','FINALIZADA')),
        FechaInicio   DATETIME2(0) NOT NULL CONSTRAINT DF_Limpieza_Inicio DEFAULT SYSDATETIME(),
        FechaFin      DATETIME2(0) NULL,
        FinalizadaPor INT NULL CONSTRAINT FK_Limpieza_Finaliza REFERENCES seg.Usuario(IdUsuario),
        Observaciones VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        CONSTRAINT CK_Limpieza_Fechas CHECK ((Estado = 'EN_PROCESO' AND FechaFin IS NULL AND FinalizadaPor IS NULL)
                                          OR (Estado = 'FINALIZADA' AND FechaFin IS NOT NULL AND FechaFin >= FechaInicio AND FinalizadaPor IS NOT NULL)));
    CREATE UNIQUE INDEX UX_Limpieza_EnProceso ON hab.Limpieza(IdHabitacion) WHERE Estado = 'EN_PROCESO';
    CREATE INDEX IX_Limpieza_Fin ON hab.Limpieza(FechaFin) INCLUDE (IdHabitacion, IdEmpleado);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_IniciarLimpieza @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(15), @Quien VARCHAR(170);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdUsuario AND Activo = 1)
        THROW 50222, N'Solo un empleado activo puede registrar limpiezas.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
        IF @Estado IS NULL THROW 50220, N'La habitación no existe.', 1;
        IF @Estado <> 'LIMPIEZA' THROW 50221, N'La habitación no está pendiente de limpieza.', 1;
        SELECT @Quien = CONCAT(p.Nombre, ' ', p.Apellidos)
        FROM hab.Limpieza l JOIN dbo.Persona p ON p.IdPersona = l.IdEmpleado
        WHERE l.IdHabitacion = @IdHabitacion AND l.Estado = 'EN_PROCESO';
        IF @Quien IS NOT NULL
        BEGIN
            DECLARE @msg NVARCHAR(250) = CONCAT(N'La habitación ya está en limpieza (', @Quien, N').');
            THROW 50223, @msg, 1;
        END
        INSERT hab.Limpieza(IdHabitacion, IdEmpleado) VALUES (@IdHabitacion, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Termina la limpieza. La habitación queda DISPONIBLE salvo que tenga solicitudes de mantenimiento abiertas
-- (entonces MANTENIMIENTO o FUERA_SERVICIO). Devuelve el estado final de la habitación
CREATE OR ALTER PROCEDURE hab.sp_FinalizarLimpieza @IdHabitacion INT, @Observaciones VARCHAR(300) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdLimpieza INT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdLimpieza = l.IdLimpieza FROM hab.Limpieza l WITH (UPDLOCK, HOLDLOCK)
        WHERE l.IdHabitacion = @IdHabitacion AND l.Estado = 'EN_PROCESO';
        IF @IdLimpieza IS NULL
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
                THROW 50220, N'La habitación no existe.', 1;
            THROW 50224, N'No hay una limpieza en curso en esa habitación: iníciela primero.', 1;
        END
        UPDATE hab.Limpieza SET Estado = 'FINALIZADA', FechaFin = SYSDATETIME(), FinalizadaPor = @IdUsuario,
                                Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), '')
        WHERE IdLimpieza = @IdLimpieza;
        UPDATE h SET Estado = CASE
                WHEN EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion
                             AND s.Estado IN ('PENDIENTE','EN_PROCESO') AND s.FueraDeServicio = 1) THEN 'FUERA_SERVICIO'
                WHEN EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion
                             AND s.Estado IN ('PENDIENTE','EN_PROCESO')) THEN 'MANTENIMIENTO'
                ELSE 'DISPONIBLE' END
        FROM hab.Habitacion h
        WHERE h.IdHabitacion = @IdHabitacion AND h.Estado = 'LIMPIEZA';
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT h.IdHabitacion, h.Codigo, h.Estado FROM hab.Habitacion h WHERE h.IdHabitacion = @IdHabitacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estado de limpieza de cada habitación activa: PENDIENTE, EN_LIMPIEZA, LIMPIA (terminada hoy) o MANTENIMIENTO
CREATE OR ALTER FUNCTION hab.fn_EstadoLimpieza() RETURNS TABLE
AS RETURN
SELECT h.IdHabitacion, h.Codigo, h.Estado AS EstadoHabitacion, p.Numero AS Piso, p.IdEdificio, ed.Nombre AS Edificio,
       CASE WHEN a.IdLimpieza IS NOT NULL THEN 'EN_LIMPIEZA'
            WHEN h.Estado = 'LIMPIEZA' THEN 'PENDIENTE'
            WHEN h.Estado IN ('MANTENIMIENTO','FUERA_SERVICIO') THEN 'MANTENIMIENTO'
            WHEN u.IdLimpieza IS NOT NULL THEN 'LIMPIA' END AS EstadoLimpieza,
       COALESCE(a.IdLimpieza, u.IdLimpieza) AS IdLimpieza,
       COALESCE(a.IdEmpleado, u.IdEmpleado) AS IdEmpleado,
       COALESCE(a.FechaInicio, u.FechaInicio) AS FechaInicio, u.FechaFin,
       (SELECT COUNT(*) FROM hab.SolicitudMantenimiento s WHERE s.IdHabitacion = h.IdHabitacion AND s.Estado IN ('PENDIENTE','EN_PROCESO')) AS SolicitudesAbiertas
FROM hab.Habitacion h
JOIN hab.Piso p ON p.IdPiso = h.IdPiso
JOIN hab.Edificio ed ON ed.IdEdificio = p.IdEdificio
OUTER APPLY (SELECT TOP (1) l.IdLimpieza, l.IdEmpleado, l.FechaInicio FROM hab.Limpieza l
             WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'EN_PROCESO') a
OUTER APPLY (SELECT TOP (1) l.IdLimpieza, l.IdEmpleado, l.FechaInicio, l.FechaFin FROM hab.Limpieza l
             WHERE l.IdHabitacion = h.IdHabitacion AND l.Estado = 'FINALIZADA' AND l.FechaFin >= CAST(SYSDATETIME() AS DATE)
             ORDER BY l.FechaFin DESC) u
WHERE h.Activa = 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_PanelLimpieza @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    SELECT ISNULL(SUM(IIF(EstadoLimpieza = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(EstadoLimpieza = 'EN_LIMPIEZA', 1, 0)), 0) AS EnLimpieza,
           ISNULL(SUM(IIF(EstadoLimpieza = 'LIMPIA', 1, 0)), 0) AS LimpiasHoy,
           ISNULL(SUM(IIF(EstadoLimpieza = 'MANTENIMIENTO', 1, 0)), 0) AS RequierenMantenimiento
    FROM hab.fn_EstadoLimpieza();
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla: Habitación | Piso | Estado de limpieza | Empleado
CREATE OR ALTER PROCEDURE hab.sp_ListarLimpieza
    @IdUsuario INT, @Estado VARCHAR(15) = NULL, @IdEdificio INT = NULL, @Pagina INT = 1, @Tamano INT = 100
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, e.IdHabitacion, e.Codigo AS Habitacion, e.Piso, e.IdEdificio, e.Edificio,
           e.EstadoHabitacion, e.EstadoLimpieza, e.IdLimpieza, e.IdEmpleado,
           IIF(p.IdPersona IS NULL, NULL, CONCAT(p.Nombre, ' ', p.Apellidos)) AS Empleado,
           e.FechaInicio, e.FechaFin, e.SolicitudesAbiertas
    FROM hab.fn_EstadoLimpieza() e
    LEFT JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado
    WHERE e.EstadoLimpieza IS NOT NULL
      AND (@Estado IS NULL OR e.EstadoLimpieza = @Estado)
      AND (@IdEdificio IS NULL OR e.IdEdificio = @IdEdificio)
    ORDER BY CASE e.EstadoLimpieza WHEN 'EN_LIMPIEZA' THEN 0 WHEN 'PENDIENTE' THEN 1 WHEN 'MANTENIMIENTO' THEN 2 ELSE 3 END, e.Codigo
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- "Ver detalles": últimas limpiezas de una habitación
CREATE OR ALTER PROCEDURE hab.sp_HistorialLimpieza @IdHabitacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'LIMPIEZA', 'V';
    IF NOT EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacion)
        THROW 50220, N'La habitación no existe.', 1;
    SELECT TOP (30) l.IdLimpieza, l.Estado, l.FechaInicio, l.FechaFin, l.Observaciones,
           CONCAT(p.Nombre, ' ', p.Apellidos) AS Empleado,
           IIF(f.IdPersona IS NULL, NULL, CONCAT(f.Nombre, ' ', f.Apellidos)) AS FinalizadaPor
    FROM hab.Limpieza l
    JOIN dbo.Persona p ON p.IdPersona = l.IdEmpleado
    LEFT JOIN dbo.Persona f ON f.IdPersona = l.FinalizadaPor
    WHERE l.IdHabitacion = @IdHabitacion
    ORDER BY l.FechaInicio DESC, l.IdLimpieza DESC;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   8. COCTELERÍA: las bebidas del bar se piden al restaurante, a la habitación o a la piscina
   (siempre a la cuenta de una estadía activa). El bartender trabaja por línea de pedido; un pedido
   solo de bar avanza solo. En pedidos mixtos la cocina sigue manejando el estado del pedido
   ===================================================================================== */
IF COL_LENGTH('coc.CategoriaMenu', 'Area') IS NULL
    ALTER TABLE coc.CategoriaMenu ADD Area VARCHAR(6) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_CategoriaMenu_Area DEFAULT 'COCINA'
        CONSTRAINT CK_CategoriaMenu_Area CHECK (Area IN ('COCINA','BAR'));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Clasificación inicial: la categoría de bebidas la prepara el bar (se puede cambiar con coc.sp_CambiarAreaCategoria)
UPDATE coc.CategoriaMenu SET Area = 'BAR' WHERE Nombre = N'Bebidas' AND Area = 'COCINA'
    AND NOT EXISTS (SELECT 1 FROM coc.CategoriaMenu WHERE Area = 'BAR');
IF COL_LENGTH('coc.Pedido', 'Destino') IS NULL
    ALTER TABLE coc.Pedido ADD
        Destino   VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Pedido_Destino DEFAULT 'HABITACION'
                  CONSTRAINT CK_Pedido_Destino CHECK (Destino IN ('HABITACION','RESTAURANTE','PISCINA')),
        Ubicacion VARCHAR(30) COLLATE Modern_Spanish_CI_AS NULL;     -- mesa del restaurante o lugar en la piscina
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('coc.CK_Pedido_Ubicacion', 'C') IS NULL
    ALTER TABLE coc.Pedido WITH CHECK ADD CONSTRAINT CK_Pedido_Ubicacion CHECK (Destino = 'HABITACION' OR Ubicacion IS NOT NULL);
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Avance del bar por línea (sin fila = PENDIENTE). Va aparte porque el detalle de un pedido
-- confirmado no se puede modificar (coc.trg_PedidoDetalle_Validar)
IF OBJECT_ID('coc.PreparacionBar', 'U') IS NULL
    CREATE TABLE coc.PreparacionBar(
        IdPedidoDetalle INT NOT NULL CONSTRAINT PK_PreparacionBar PRIMARY KEY
                        CONSTRAINT FK_PreparacionBar_Detalle REFERENCES coc.PedidoDetalle(IdPedidoDetalle),
        Estado          VARCHAR(15) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_PreparacionBar_Estado CHECK (Estado IN ('EN_PREPARACION','LISTO')),
        IdBartender     INT NOT NULL CONSTRAINT FK_PreparacionBar_Usuario REFERENCES seg.Usuario(IdUsuario),
        FechaInicio     DATETIME2(0) NOT NULL CONSTRAINT DF_PreparacionBar_Inicio DEFAULT SYSDATETIME(),
        FechaListo      DATETIME2(0) NULL,
        CONSTRAINT CK_PreparacionBar_Fechas CHECK ((Estado = 'EN_PREPARACION' AND FechaListo IS NULL)
                                                OR (Estado = 'LISTO' AND FechaListo IS NOT NULL AND FechaListo >= FechaInicio)));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; los parámetros nuevos son opcionales y van al final.)
-- @Destino: HABITACION (por defecto, como antes), RESTAURANTE o PISCINA con @Ubicacion (mesa o lugar).
-- @SoloBar = 1: pedido de Coctelería, todos los productos deben ser del bar.
-- Si el servicio tiene horario configurado en adm.HorarioServicio, fuera de él no se reciben pedidos
-- @Items (JSON): [{"IdProducto":3,"Cantidad":2}, ...]
CREATE OR ALTER PROCEDURE coc.sp_CrearPedido @IdReservaHabitacion INT, @Items VARCHAR(MAX), @Notas VARCHAR(300) = NULL,
                                    @IdClienteSolicitante INT = NULL, @IdPedido INT OUTPUT,
                                    @Destino VARCHAR(12) = 'HABITACION', @Ubicacion VARCHAR(30) = NULL, @SoloBar BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Det TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL);
    DECLARE @IdHab INT, @IdCliente INT, @EstadoRes VARCHAR(12), @EstadoLin VARCHAR(10), @MinPrep INT, @Cola INT;
    -- 012 (inicio)
    DECLARE @Servicio VARCHAR(20), @MsgHorario NVARCHAR(200);
    SET @Destino = ISNULL(@Destino, 'HABITACION');
    SET @Ubicacion = NULLIF(LTRIM(RTRIM(@Ubicacion)), '');
    IF @Destino NOT IN ('HABITACION','RESTAURANTE','PISCINA') THROW 50255, N'Destino inválido: HABITACION, RESTAURANTE o PISCINA.', 1;
    IF @Destino <> 'HABITACION' AND @Ubicacion IS NULL THROW 50256, N'Indique la mesa o el lugar de entrega.', 1;
    IF @Destino = 'HABITACION' SET @Ubicacion = NULL;
    -- 012 (fin)
    IF ISNULL(ISJSON(@Items), 0) = 0 THROW 50070, N'Detalle del pedido inválido.', 1;
    INSERT @Det(IdProducto, Cantidad)
    SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Items) WITH (IdProducto INT, Cantidad INT)
    WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
    IF NOT EXISTS (SELECT 1 FROM @Det) OR EXISTS (SELECT 1 FROM @Det WHERE Cantidad NOT BETWEEN 1 AND 50)
        THROW 50071, N'Cantidades inválidas (1 a 50 por producto).', 1;
    -- 012 (inicio)
    IF @SoloBar = 1 AND EXISTS (SELECT 1 FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto
                                JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE c.Area <> 'BAR')
        THROW 50250, N'Coctelería solo registra productos del bar.', 1;
    SET @Servicio = CASE WHEN @SoloBar = 1 THEN 'COCTELERIA'
                         WHEN @Destino = 'HABITACION' THEN 'SERVICIO_HABITACION' ELSE @Destino END;
    IF adm.fn_ServicioAbierto(@Servicio) = 0
    BEGIN
        SET @MsgHorario = CONCAT(N'El servicio (', @Servicio, N') está fuera de su horario de atención.');
        THROW 50251, @MsgHorario, 1;
    END
    -- 012 (fin)
    SELECT @IdHab = lin.IdHabitacion, @IdCliente = r.IdCliente, @EstadoRes = r.Estado, @EstadoLin = lin.Estado
    FROM res.ReservaHabitacion lin JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
    IF @IdHab IS NULL OR @EstadoRes <> 'CHECKIN' OR @EstadoLin <> 'ACTIVA'
        THROW 50072, N'Solo se puede pedir servicio a la habitación durante una estadía activa.', 1;
    IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        -- Verificación en tiempo real: bloquea los productos para que dos pedidos no se lleven la última unidad
        IF EXISTS (SELECT 1 FROM @Det d LEFT JOIN coc.ProductoMenu p WITH (UPDLOCK, HOLDLOCK) ON p.IdProducto = d.IdProducto
                   WHERE p.IdProducto IS NULL OR p.Disponible = 0 OR (p.Stock IS NOT NULL AND p.Stock < d.Cantidad))
            THROW 50073, N'Uno o más productos no están disponibles o no hay existencias suficientes.', 1;
        SELECT @MinPrep = MAX(p.MinutosPreparacion) FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        SELECT @Cola = COUNT(*) FROM coc.Pedido WHERE Estado IN ('CONFIRMADO','EN_PREPARACION');
        INSERT coc.Pedido(IdReservaHabitacion, IdHabitacion, Notas, MinPreparacionEst, MinEmpaqueEst, MinEntregaEst, Destino, Ubicacion)
        VALUES (@IdReservaHabitacion, @IdHab, @Notas,
                @MinPrep + @Cola * CAST(dbo.fn_Param('MIN_POR_PEDIDO_EN_COLA') AS INT),
                CAST(dbo.fn_Param('MIN_EMPAQUE') AS INT), CAST(dbo.fn_Param('MIN_ENTREGA') AS INT), @Destino, @Ubicacion);
        SET @IdPedido = SCOPE_IDENTITY();
        INSERT coc.PedidoDetalle(IdPedido, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdPedido, d.IdProducto, d.Cantidad, p.Precio FROM @Det d JOIN coc.ProductoMenu p ON p.IdProducto = d.IdProducto;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM coc.vw_SeguimientoPedido WHERE IdPedido = @IdPedido;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estado de cada línea del bar: PENDIENTE, EN_PREPARACION, LISTO, ENTREGADO o CANCELADO
CREATE OR ALTER FUNCTION coc.fn_LineasBar() RETURNS TABLE
AS RETURN
SELECT d.IdPedidoDetalle, d.IdPedido, d.IdProducto, pm.Nombre AS Producto, d.Cantidad, d.Notas AS NotasLinea,
       p.Estado AS EstadoPedido, p.Destino, p.Ubicacion, p.Notas, p.FechaPedido, h.Codigo AS Habitacion,
       CASE WHEN p.Estado = 'CANCELADO' THEN 'CANCELADO'
            WHEN p.Estado IN ('EN_CAMINO','ENTREGADO') THEN 'ENTREGADO'
            WHEN b.Estado = 'LISTO' OR p.Estado = 'EMPAQUETADO' THEN 'LISTO'
            WHEN b.Estado = 'EN_PREPARACION' THEN 'EN_PREPARACION'
            ELSE 'PENDIENTE' END AS EstadoLinea,
       b.IdBartender, b.FechaInicio, b.FechaListo, p.FechaEntregado,
       CAST(CASE WHEN EXISTS (SELECT 1 FROM coc.PedidoDetalle d2 JOIN coc.ProductoMenu p2 ON p2.IdProducto = d2.IdProducto
                              JOIN coc.CategoriaMenu c2 ON c2.IdCategoria = p2.IdCategoria
                              WHERE d2.IdPedido = d.IdPedido AND c2.Area <> 'BAR') THEN 0 ELSE 1 END AS BIT) AS SoloBar
FROM coc.PedidoDetalle d
JOIN coc.Pedido p ON p.IdPedido = d.IdPedido
JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria AND c.Area = 'BAR'
JOIN hab.Habitacion h ON h.IdHabitacion = p.IdHabitacion
LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_PanelBar @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT ISNULL(SUM(IIF(EstadoLinea = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(EstadoLinea = 'EN_PREPARACION', 1, 0)), 0) AS EnPreparacion,
           ISNULL(SUM(IIF(EstadoLinea = 'LISTO', 1, 0)), 0) AS Listos,
           ISNULL(SUM(IIF(EstadoLinea = 'ENTREGADO' AND FechaEntregado >= CAST(SYSDATETIME() AS DATE), 1, 0)), 0) AS EntregadosHoy
    FROM coc.fn_LineasBar()
    WHERE EstadoLinea IN ('PENDIENTE','EN_PREPARACION','LISTO') OR FechaPedido >= DATEADD(DAY, -1, CAST(SYSDATETIME() AS DATE));
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tabla: Pedido | Mesa/Habitación | Bebida | Cantidad | Estado. Sin @Estado: lo que está en curso
CREATE OR ALTER PROCEDURE coc.sp_ListarBar
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Fecha DATE = NULL, @Pagina INT = 1, @Tamano INT = 100
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT COUNT(*) OVER () AS TotalFilas, l.IdPedidoDetalle, l.IdPedido, l.Destino, l.Ubicacion, l.Habitacion,
           l.IdProducto, l.Producto, l.Cantidad, l.EstadoLinea, l.EstadoPedido, l.SoloBar, l.Notas, l.FechaPedido,
           l.FechaInicio, l.FechaListo, IIF(u.IdPersona IS NULL, NULL, CONCAT(u.Nombre, ' ', u.Apellidos)) AS Bartender
    FROM coc.fn_LineasBar() l
    LEFT JOIN dbo.Persona u ON u.IdPersona = l.IdBartender
    WHERE ((@Estado IS NULL AND l.EstadoLinea IN ('PENDIENTE','EN_PREPARACION','LISTO'))
           OR l.EstadoLinea IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Fecha IS NULL OR CAST(l.FechaPedido AS DATE) = @Fecha)
    ORDER BY CASE l.EstadoLinea WHEN 'PENDIENTE' THEN 0 WHEN 'EN_PREPARACION' THEN 1 WHEN 'LISTO' THEN 2 ELSE 3 END,
             l.FechaPedido, l.IdPedidoDetalle
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Avanza un pedido solo de bar por las etapas válidas hasta @Destino (respeta dbo.TransicionEstado)
CREATE OR ALTER PROCEDURE coc.sp_AvanzarPedidoBar @IdPedido INT, @Hasta VARCHAR(15), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Actual VARCHAR(15) = (SELECT Estado FROM coc.Pedido WHERE IdPedido = @IdPedido);
    IF @Actual = 'PENDIENTE'
    BEGIN
        UPDATE coc.Pedido SET Estado = 'CONFIRMADO', FechaConfirmado = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'PENDIENTE';
        SET @Actual = 'CONFIRMADO';
    END
    IF @Actual = 'CONFIRMADO'
    BEGIN
        UPDATE coc.Pedido SET Estado = 'EN_PREPARACION', FechaPreparacion = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'CONFIRMADO';
        SET @Actual = 'EN_PREPARACION';
    END
    IF @Hasta = 'EMPAQUETADO' AND @Actual = 'EN_PREPARACION'
        UPDATE coc.Pedido SET Estado = 'EMPAQUETADO', FechaEmpaquetado = SYSDATETIME(), IdUsuarioCocina = @IdUsuario
        WHERE IdPedido = @IdPedido AND Estado = 'EN_PREPARACION';
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_IniciarPreparacionBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        IF EXISTS (SELECT 1 FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle)
            THROW 50253, N'Esa bebida ya está en preparación o lista.', 1;
        INSERT coc.PreparacionBar(IdPedidoDetalle, Estado, IdBartender) VALUES (@IdPedidoDetalle, 'EN_PREPARACION', @IdUsuario);
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EN_PREPARACION', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Bebida lista. Si el pedido es solo de bar y ya no quedan bebidas por preparar, pasa a EMPAQUETADO
-- (listo para que el mesero lo lleve, igual que un pedido de cocina)
CREATE OR ALTER PROCEDURE coc.sp_MarcarListoBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT, @EstadoLinea VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        SELECT @EstadoLinea = Estado FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @EstadoLinea = 'LISTO' THROW 50253, N'Esa bebida ya está lista.', 1;
        IF @EstadoLinea IS NULL
            INSERT coc.PreparacionBar(IdPedidoDetalle, Estado, IdBartender, FechaListo)
            VALUES (@IdPedidoDetalle, 'LISTO', @IdUsuario, SYSDATETIME());
        ELSE
            UPDATE coc.PreparacionBar SET Estado = 'LISTO', FechaListo = SYSDATETIME() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 AND NOT EXISTS (SELECT 1 FROM coc.PedidoDetalle d
                                        LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle
                                        WHERE d.IdPedido = @IdPedido AND ISNULL(b.Estado, '') <> 'LISTO')
            EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EMPAQUETADO', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Productos del bar (formulario del mesero y "reportar agotado")
CREATE OR ALTER PROCEDURE coc.sp_ListarProductosBar @IdUsuario INT, @SoloDisponibles BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SELECT p.IdProducto, p.Nombre, p.Descripcion, p.Precio, p.Stock, p.Disponible, c.Nombre AS Categoria
    FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria
    WHERE c.Area = 'BAR' AND c.Activa = 1
      AND (@SoloDisponibles = 0 OR (p.Disponible = 1 AND (p.Stock IS NULL OR p.Stock > 0)))
    ORDER BY c.Nombre, p.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- El bartender saca un producto del menú (no cambia precios ni existencias)
CREATE OR ALTER PROCEDURE coc.sp_ReportarAgotadoBar @IdProducto INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Area VARCHAR(6);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    SELECT @Area = c.Area FROM coc.ProductoMenu p JOIN coc.CategoriaMenu c ON c.IdCategoria = p.IdCategoria WHERE p.IdProducto = @IdProducto;
    IF @Area IS NULL THROW 50259, N'El producto no existe.', 1;
    IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
    UPDATE coc.ProductoMenu SET Disponible = 0 WHERE IdProducto = @IdProducto;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Categorías del menú con el área que las prepara (Restaurante)
CREATE OR ALTER PROCEDURE coc.sp_ListarCategoriasArea @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'V';
    SELECT c.IdCategoria, c.Nombre, c.Area, c.Activa, (SELECT COUNT(*) FROM coc.ProductoMenu p WHERE p.IdCategoria = c.IdCategoria) AS Productos
    FROM coc.CategoriaMenu c ORDER BY c.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Estadías activas para que el mesero cargue el pedido a la habitación del huésped (por habitación, código o nombre)
CREATE OR ALTER PROCEDURE coc.sp_BuscarEstadiasActivas @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT TOP (30) l.IdReservaHabitacion, r.IdReserva, r.CodigoReserva, h.Codigo AS Habitacion,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, r.FechaSalida
    FROM res.ReservaHabitacion l
    JOIN res.Reserva r ON r.IdReserva = l.IdReserva AND r.Estado = 'CHECKIN'
    JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    WHERE l.Estado = 'ACTIVA'
      AND (@Texto IS NULL OR h.Codigo LIKE CONCAT('%', @Texto, '%') OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%'))
    ORDER BY h.Codigo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Qué categorías prepara el bar (Restaurante / COCINA:E)
CREATE OR ALTER PROCEDURE coc.sp_CambiarAreaCategoria @IdCategoria INT, @Area VARCHAR(6), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    IF @Area NOT IN ('COCINA','BAR') THROW 50254, N'Área inválida: COCINA o BAR.', 1;
    UPDATE coc.CategoriaMenu SET Area = @Area WHERE IdCategoria = @IdCategoria;
    IF @@ROWCOUNT = 0 THROW 50259, N'La categoría no existe.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   9. APROBACIONES DEL JEFE GENERAL
   - Una solicitud guarda la operación (Datos JSON), quién la pidió y por qué.
   - Solo el Jefe General la resuelve (APROBACIONES:E y NivelAutoridad >= 100), con fecha, hora y motivo.
   - Aprobar y ejecutar ocurren en la MISMA transacción; el UPDATE ... WHERE Estado = 'PENDIENTE' y el
     trigger de control garantizan que una solicitud no se resuelve ni se ejecuta dos veces.
   - Si quien registra la operación ya es el Jefe General, queda aprobada por él en el acto.
   ===================================================================================== */
IF OBJECT_ID('adm.SolicitudAprobacion', 'U') IS NULL
BEGIN
    CREATE TABLE adm.SolicitudAprobacion(
        IdSolicitud        INT IDENTITY(1,1) CONSTRAINT PK_SolicitudAprobacion PRIMARY KEY,
        CodigoSolicitud    AS ('APR-' + RIGHT('000000' + CAST(IdSolicitud AS VARCHAR(10)), 6)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        Tipo               VARCHAR(30) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Tipo CHECK (Tipo IN
                               ('DESCUENTO_EXTRAORDINARIO','CAMBIO_SALARIO','CAMBIO_TARIFA_HABITACION','CAMBIO_PRECIO_PRODUCTO',
                                'DEVOLUCION_EXCEPCIONAL','CANCELACION_EXCEPCIONAL','CAMBIO_PARAMETRO','OTRA')),
        Entidad            VARCHAR(20) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Entidad CHECK (Entidad IN
                               ('RESERVA','EMPLEADO','TIPO_HABITACION','PRODUCTO','PARAMETRO','GENERAL')),
        IdEntidad          INT NULL,
        Referencia         VARCHAR(50) COLLATE Modern_Spanish_CI_AS NULL,           -- clave legible (código de reserva, parámetro...)
        Resumen            VARCHAR(300) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Datos              VARCHAR(MAX) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_SolicitudAprob_Datos CHECK (ISJSON(Datos) = 1),
        Motivo             VARCHAR(500) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Estado             VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_SolicitudAprob_Estado DEFAULT 'PENDIENTE'
                           CONSTRAINT CK_SolicitudAprob_Estado CHECK (Estado IN ('PENDIENTE','APROBADA','RECHAZADA','CANCELADA')),
        SolicitadoPor      INT NOT NULL CONSTRAINT FK_SolicitudAprob_Solicita REFERENCES seg.Usuario(IdUsuario),
        FechaSolicitud     DATETIME2(0) NOT NULL CONSTRAINT DF_SolicitudAprob_Fecha DEFAULT SYSDATETIME(),
        ResueltoPor        INT NULL CONSTRAINT FK_SolicitudAprob_Resuelve REFERENCES seg.Usuario(IdUsuario),
        FechaResolucion    DATETIME2(0) NULL,
        MotivoResolucion   VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        FechaEjecucion     DATETIME2(0) NULL,
        ResultadoEjecucion VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        RowVer             ROWVERSION,
        CONSTRAINT CK_SolicitudAprob_Resolucion CHECK (
               (Estado = 'PENDIENTE' AND ResueltoPor IS NULL AND FechaResolucion IS NULL AND MotivoResolucion IS NULL)
            OR (Estado IN ('APROBADA','RECHAZADA','CANCELADA') AND ResueltoPor IS NOT NULL AND FechaResolucion IS NOT NULL
                AND MotivoResolucion IS NOT NULL)),
        CONSTRAINT CK_SolicitudAprob_Ejecucion CHECK (FechaEjecucion IS NULL OR Estado = 'APROBADA'));
    -- No puede haber dos solicitudes pendientes de la misma operación sobre el mismo registro
    CREATE UNIQUE INDEX UX_SolicitudAprob_PendienteEntidad ON adm.SolicitudAprobacion(Tipo, Entidad, IdEntidad)
        WHERE Estado = 'PENDIENTE' AND IdEntidad IS NOT NULL;
    CREATE UNIQUE INDEX UX_SolicitudAprob_PendienteReferencia ON adm.SolicitudAprobacion(Tipo, Referencia)
        WHERE Estado = 'PENDIENTE' AND IdEntidad IS NULL AND Referencia IS NOT NULL;
    CREATE INDEX IX_SolicitudAprob_Estado ON adm.SolicitudAprobacion(Estado, FechaSolicitud);
    CREATE INDEX IX_SolicitudAprob_Solicitante ON adm.SolicitudAprobacion(SolicitadoPor, FechaSolicitud);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Historial inmutable: lo pedido no cambia, una resolución no se cambia y la ejecución se registra una vez
CREATE OR ALTER TRIGGER adm.trg_SolicitudAprobacion_Control ON adm.SolicitudAprobacion AFTER UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) AND EXISTS (SELECT 1 FROM deleted)
        THROW 50279, N'Las solicitudes de aprobación no se eliminan.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdSolicitud = i.IdSolicitud
               WHERE i.Tipo <> d.Tipo OR i.Entidad <> d.Entidad OR ISNULL(i.IdEntidad, -1) <> ISNULL(d.IdEntidad, -1)
                  OR i.Datos <> d.Datos OR i.Motivo <> d.Motivo OR i.SolicitadoPor <> d.SolicitadoPor
                  OR i.FechaSolicitud <> d.FechaSolicitud
                  OR (d.Estado <> 'PENDIENTE' AND (i.Estado <> d.Estado OR ISNULL(i.ResueltoPor, -1) <> ISNULL(d.ResueltoPor, -1)
                                                   OR ISNULL(i.MotivoResolucion, '') <> ISNULL(d.MotivoResolucion, '')))
                  OR (d.FechaEjecucion IS NOT NULL AND (i.FechaEjecucion <> d.FechaEjecucion
                                                       OR ISNULL(i.ResultadoEjecucion, '') <> ISNULL(d.ResultadoEjecucion, ''))))
        THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Ejecuta la operación de una solicitud APROBADA y todavía sin ejecutar (interno: no lo llama la API)
CREATE OR ALTER PROCEDURE adm.sp_EjecutarSolicitud @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Tipo VARCHAR(30), @Datos VARCHAR(MAX), @IdEntidad INT, @Referencia VARCHAR(50), @Codigo VARCHAR(10),
            @Motivo VARCHAR(500), @Resultado VARCHAR(300), @Filas INT, @IdDescuento INT, @MotivoCancel VARCHAR(300);
    SELECT @Tipo = Tipo, @Datos = Datos, @IdEntidad = IdEntidad, @Referencia = Referencia, @Codigo = CodigoSolicitud, @Motivo = Motivo
    FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK)
    WHERE IdSolicitud = @IdSolicitud AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
    IF @Tipo IS NULL THROW 50261, N'La solicitud no está aprobada o ya fue ejecutada.', 1;

    -- Los triggers de tarifas y salarios reconocen esta marca como una operación autorizada
    EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = @IdSolicitud;
    BEGIN TRY
        IF @Tipo = 'DESCUENTO_EXTRAORDINARIO'
        BEGIN
            -- Cortesía de un solo uso creada para esta reservación y aplicada por el Jefe General
            INSERT res.Descuento(Codigo, Nombre, Clase, Tipo, Valor, AplicaA, UsosMaximos)
            VALUES (NULL, LEFT(CONCAT('Descuento extraordinario ', @Codigo), 80), 'CORTESIA',
                    JSON_VALUE(@Datos, '$.Tipo'), CAST(JSON_VALUE(@Datos, '$.Valor') AS DECIMAL(12,2)),
                    JSON_VALUE(@Datos, '$.AplicaA'), 1);
            SET @IdDescuento = SCOPE_IDENTITY();
            EXEC res.sp_AplicarDescuento @IdReserva = @IdEntidad, @IdDescuento = @IdDescuento, @IdUsuario = @IdUsuario;
            SET @Resultado = 'Descuento aplicado a la reservación.';
        END
        ELSE IF @Tipo = 'CAMBIO_SALARIO'
        BEGIN
            UPDATE rh.Empleado
            SET TipoSalario = JSON_VALUE(@Datos, '$.TipoSalario'), MontoSalario = CAST(JSON_VALUE(@Datos, '$.MontoSalario') AS DECIMAL(12,2))
            WHERE IdEmpleado = @IdEntidad
              AND TipoSalario = JSON_VALUE(@Datos, '$.TipoSalarioAnterior')
              AND MontoSalario = CAST(JSON_VALUE(@Datos, '$.MontoSalarioAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Salario actualizado.';
        END
        ELSE IF @Tipo = 'CAMBIO_TARIFA_HABITACION'
        BEGIN
            UPDATE hab.TipoHabitacion
            SET PrecioNoche = CAST(JSON_VALUE(@Datos, '$.PrecioNoche') AS DECIMAL(12,2)),
                PrecioPersonaExtra = CAST(JSON_VALUE(@Datos, '$.PrecioPersonaExtra') AS DECIMAL(12,2))
            WHERE IdTipoHabitacion = @IdEntidad
              AND PrecioNoche = CAST(JSON_VALUE(@Datos, '$.PrecioNocheAnterior') AS DECIMAL(12,2))
              AND PrecioPersonaExtra = CAST(JSON_VALUE(@Datos, '$.PrecioPersonaExtraAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Tarifa del tipo de habitación actualizada.';
        END
        ELSE IF @Tipo = 'CAMBIO_PRECIO_PRODUCTO'
        BEGIN
            UPDATE coc.ProductoMenu SET Precio = CAST(JSON_VALUE(@Datos, '$.Precio') AS DECIMAL(12,2))
            WHERE IdProducto = @IdEntidad AND Precio = CAST(JSON_VALUE(@Datos, '$.PrecioAnterior') AS DECIMAL(12,2));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Precio del producto actualizado.';
        END
        ELSE IF @Tipo = 'CANCELACION_EXCEPCIONAL'
        BEGIN
            SET @MotivoCancel = LEFT(CONCAT('Cancelación excepcional ', @Codigo, ': ', @Motivo), 300);
            EXEC res.sp_CancelarReserva @IdReserva = @IdEntidad, @Motivo = @MotivoCancel, @IdUsuario = @IdUsuario,
                                        @MetodoReembolso = N'TRANSFERENCIA', @IdSolicitudAprobacion = @IdSolicitud;
            SET @Resultado = 'Reservación cancelada con la penalización autorizada.';
        END
        ELSE IF @Tipo = 'DEVOLUCION_EXCEPCIONAL'
        BEGIN
            INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
            VALUES (@IdEntidad, 'REEMBOLSO', JSON_VALUE(@Datos, '$.Metodo'), CAST(JSON_VALUE(@Datos, '$.Monto') AS DECIMAL(12,2)),
                    @Codigo, @IdUsuario);
            SET @Resultado = 'Devolución registrada como reembolso.';
        END
        ELSE IF @Tipo = 'CAMBIO_PARAMETRO'
        BEGIN
            UPDATE dbo.Parametro SET Valor = CAST(JSON_VALUE(@Datos, '$.Valor') AS DECIMAL(18,4))
            WHERE Clave = @Referencia AND Valor = CAST(JSON_VALUE(@Datos, '$.ValorAnterior') AS DECIMAL(18,4));
            SET @Filas = @@ROWCOUNT;
            SET @Resultado = 'Parámetro actualizado.';
        END
        ELSE
            SET @Resultado = 'Excepción autorizada: no requiere una operación automática.';

        IF @Filas = 0
            THROW 50267, N'El dato cambió desde que se creó la solicitud: recházela y registre una nueva.', 1;
        EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = NULL;
    END TRY
    BEGIN CATCH
        EXEC sys.sp_set_session_context @key = N'IdSolicitudAprobacion', @value = NULL;
        THROW;
    END CATCH
    UPDATE adm.SolicitudAprobacion SET FechaEjecucion = SYSDATETIME(), ResultadoEjecucion = @Resultado
    WHERE IdSolicitud = @IdSolicitud AND FechaEjecucion IS NULL;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Registra una solicitud (interno: lo llaman los procedimientos de cada módulo dentro de su transacción)
CREATE OR ALTER PROCEDURE adm.sp_CrearSolicitud
    @Tipo VARCHAR(30), @Entidad VARCHAR(20), @IdEntidad INT = NULL, @Referencia VARCHAR(50) = NULL,
    @Resumen VARCHAR(300), @Datos VARCHAR(MAX), @Motivo VARCHAR(500), @IdUsuario INT, @AutoAprobar BIT = 0,
    @IdSolicitud INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Existente VARCHAR(10), @msg NVARCHAR(300);
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50262, N'Indique el motivo de la solicitud.', 1;
    SELECT @Existente = CodigoSolicitud FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK)
    WHERE Estado = 'PENDIENTE' AND Tipo = @Tipo AND Entidad = @Entidad
      AND ((@IdEntidad IS NOT NULL AND IdEntidad = @IdEntidad) OR (@IdEntidad IS NULL AND Referencia = @Referencia));
    IF @Existente IS NOT NULL
    BEGIN
        SET @msg = CONCAT(N'Ya existe una solicitud pendiente para esta operación (', @Existente,
                          N'): espere la decisión del Jefe General o cancélela.');
        THROW 50266, @msg, 1;
    END
    INSERT adm.SolicitudAprobacion(Tipo, Entidad, IdEntidad, Referencia, Resumen, Datos, Motivo, SolicitadoPor)
    VALUES (@Tipo, @Entidad, @IdEntidad, @Referencia, @Resumen, @Datos, @Motivo, @IdUsuario);
    SET @IdSolicitud = SCOPE_IDENTITY();
    IF @AutoAprobar = 1
    BEGIN
        UPDATE adm.SolicitudAprobacion
        SET Estado = 'APROBADA', ResueltoPor = @IdUsuario, FechaResolucion = SYSDATETIME(),
            MotivoResolucion = 'Registrada y aprobada directamente por el Jefe General.'
        WHERE IdSolicitud = @IdSolicitud;
        EXEC adm.sp_EjecutarSolicitud @IdSolicitud, @IdUsuario;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Aprobar o rechazar (solo el Jefe General). Al aprobar, la operación se ejecuta en la misma transacción
CREATE OR ALTER PROCEDURE adm.sp_ResolverSolicitud @IdSolicitud INT, @Aprobar BIT, @Motivo VARCHAR(500), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Solicitante INT, @Estado VARCHAR(10);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'E';
    IF adm.fn_EsJefe(@IdUsuario) = 0 THROW 50263, N'Solo el Jefe General puede aprobar o rechazar solicitudes.', 1;
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50262, N'Indique el motivo de la decisión.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Solicitante = SolicitadoPor, @Estado = Estado
        FROM adm.SolicitudAprobacion WITH (UPDLOCK, HOLDLOCK) WHERE IdSolicitud = @IdSolicitud;
        IF @Estado IS NULL THROW 50260, N'La solicitud de aprobación no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
        IF @Solicitante = @IdUsuario THROW 50264, N'No puede resolver una solicitud propia.', 1;
        UPDATE adm.SolicitudAprobacion
        SET Estado = IIF(@Aprobar = 1, 'APROBADA', 'RECHAZADA'), ResueltoPor = @IdUsuario,
            FechaResolucion = SYSDATETIME(), MotivoResolucion = @Motivo
        WHERE IdSolicitud = @IdSolicitud AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
        IF @Aprobar = 1 EXEC adm.sp_EjecutarSolicitud @IdSolicitud, @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Quien la pidió puede retirarla mientras siga pendiente
CREATE OR ALTER PROCEDURE adm.sp_CancelarSolicitud @IdSolicitud INT, @Motivo VARCHAR(500) = NULL, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Solicitante INT, @Estado VARCHAR(10);
    SELECT @Solicitante = SolicitadoPor, @Estado = Estado FROM adm.SolicitudAprobacion WHERE IdSolicitud = @IdSolicitud;
    IF @Estado IS NULL OR @Solicitante <> @IdUsuario THROW 50260, N'La solicitud de aprobación no existe.', 1;
    IF @Estado <> 'PENDIENTE' THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
    UPDATE adm.SolicitudAprobacion
    SET Estado = 'CANCELADA', ResueltoPor = @IdUsuario, FechaResolucion = SYSDATETIME(),
        MotivoResolucion = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Retirada por quien la solicitó.')
    WHERE IdSolicitud = @IdSolicitud AND Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0 THROW 50261, N'La solicitud ya fue resuelta: no se puede cambiar ni ejecutar de nuevo.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Otras excepciones administrativas: se registra la decisión del Jefe; no ejecutan nada automáticamente
CREATE OR ALTER PROCEDURE adm.sp_SolicitarExcepcion @Resumen VARCHAR(300), @Motivo VARCHAR(500), @IdUsuario INT,
                                                    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'C';
    SET @Resumen = NULLIF(LTRIM(RTRIM(@Resumen)), '');
    IF @Resumen IS NULL THROW 50262, N'Describa la excepción que se solicita.', 1;
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'OTRA', 'GENERAL', NULL, NULL, @Resumen, '{}', @Motivo, @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Descuento a la medida (fuera del catálogo): siempre pasa por el Jefe General
CREATE OR ALTER PROCEDURE res.sp_SolicitarDescuentoExtraordinario
    @IdReserva INT, @Tipo VARCHAR(10), @Valor DECIMAL(12,2), @AplicaA VARCHAR(19) = 'HOSPEDAJE', @Motivo VARCHAR(500),
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @Sub DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300),
            @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'E';
    IF @Tipo NOT IN ('PORCENTAJE','MONTO') OR @AplicaA NOT IN ('HOSPEDAJE','TODO','SERVICIO_HABITACION')
        THROW 50270, N'Tipo de descuento inválido (PORCENTAJE o MONTO; aplica a HOSPEDAJE, TODO o SERVICIO_HABITACION).', 1;
    IF @Valor IS NULL OR @Valor <= 0 OR (@Tipo = 'PORCENTAJE' AND @Valor > 100)
        THROW 50271, N'El valor del descuento no es válido.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado, @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
    IF @Tipo = 'MONTO' AND @AplicaA = 'HOSPEDAJE' AND @Valor > @Sub THROW 50271, N'El descuento no puede superar el monto del hospedaje.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Tipo AS Tipo, @Valor AS Valor, @AplicaA AS AplicaA FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Descuento extraordinario de ', IIF(@Tipo = 'PORCENTAJE', CONCAT(FORMAT(@Valor, '0.##'), ' %'),
                          CONCAT('CRC ', FORMAT(@Valor, 'N2'))), ' en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DESCUENTO_EXTRAORDINARIO', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Cancelación con una penalización MENOR a la que fija la política de cancelación
CREATE OR ALTER PROCEDURE res.sp_SolicitarCancelacionExcepcional
    @IdReserva INT, @PorcentajePenalizacion DECIMAL(5,2), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @PctPolitica DECIMAL(5,2), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @PorcentajePenalizacion IS NULL OR @PorcentajePenalizacion < 0 OR @PorcentajePenalizacion > 100
        THROW 50273, N'El porcentaje de penalización debe estar entre 0 y 100.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;
    SELECT @PctPolitica = PorcentajeAplicado, @Pagado = MontoPagado FROM res.fn_CalculoCancelacion(@IdReserva, SYSDATETIME());
    IF @PorcentajePenalizacion >= @PctPolitica
    BEGIN
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' % de penalización: la excepción debe ser menor. ',
                          N'Para cancelar según la política use la cancelación normal.');
        THROW 50275, @msg, 1;
    END
    SET @Datos = (SELECT @IdReserva AS IdReserva, @PorcentajePenalizacion AS PorcentajePenalizacion,
                         @PctPolitica AS PorcentajePolitica, @Pagado AS MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Cancelar ', @Codigo, ' con ', FORMAT(@PorcentajePenalizacion, '0.##'), ' % de penalización (la política aplica ',
                          FORMAT(@PctPolitica, '0.##'), ' %)');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CANCELACION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Devolución mayor a lo que corresponde por política (ver res.sp_RegistrarPago)
CREATE OR ALTER PROCEDURE res.sp_SolicitarDevolucionExcepcional
    @IdReserva INT, @Monto DECIMAL(12,2), @Metodo VARCHAR(15), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @Metodo NOT IN ('SINPE','TRANSFERENCIA','TARJETA','EFECTIVO') THROW 50274, N'Método de devolución inválido.', 1;
    IF @Monto IS NULL OR @Monto <= 0 THROW 50276, N'El monto de la devolución debe ser mayor a cero.', 1;
    SELECT @Codigo = CodigoReserva, @Pagado = MontoPagado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Codigo IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Monto > @Pagado THROW 50276, N'El monto de la devolución supera lo pagado por el cliente.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Monto AS Monto, @Metodo AS Metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Salario: si cambia y quien lo pide no es el Jefe General, crea la solicitud; si no, devuelve NULL
-- (el backend guarda entonces el cambio normalmente)
CREATE OR ALTER PROCEDURE rh.sp_SolicitarCambioSalario
    @IdEmpleado INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoAnt VARCHAR(10), @MontoAnt DECIMAL(12,2), @Nombre VARCHAR(170), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'E';
    SELECT @TipoAnt = e.TipoSalario, @MontoAnt = e.MontoSalario, @Nombre = CONCAT(p.Nombre, ' ', p.Apellidos)
    FROM rh.Empleado e JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado WHERE e.IdEmpleado = @IdEmpleado;
    IF @TipoAnt IS NULL THROW 50272, N'El empleado no existe.', 1;
    IF @TipoSalario NOT IN ('MENSUAL','POR_HORA') OR @MontoSalario IS NULL OR @MontoSalario <= 0
        THROW 50271, N'El salario indicado no es válido.', 1;
    IF (@TipoSalario = @TipoAnt AND @MontoSalario = @MontoAnt) OR adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    SET @Datos = (SELECT @IdEmpleado AS IdEmpleado, @TipoSalario AS TipoSalario, @MontoSalario AS MontoSalario,
                         @TipoAnt AS TipoSalarioAnterior, @MontoAnt AS MontoSalarioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Salario de ', @Nombre, ': ', @TipoAnt, ' CRC ', FORMAT(@MontoAnt, 'N2'), ' -> ', @TipoSalario, ' CRC ',
                               FORMAT(@MontoSalario, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Modificación de salario registrada en Empleados.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado, NULL, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Tarifa del tipo de habitación: más de PCT_CAMBIO_TARIFA_APROBACION (15 %) en el precio por noche o por persona extra
-- requiere aprobación, salvo que lo haga el Jefe General. Devuelve NULL cuando el cambio se puede guardar directamente
CREATE OR ALTER PROCEDURE hab.sp_SolicitarCambioTarifa
    @IdTipoHabitacion INT, @PrecioNoche DECIMAL(12,2), @PrecioPersonaExtra DECIMAL(12,2), @Motivo VARCHAR(500) = NULL,
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @NocheAnt DECIMAL(12,2), @ExtraAnt DECIMAL(12,2), @Nombre NVARCHAR(60), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    SELECT @NocheAnt = PrecioNoche, @ExtraAnt = PrecioPersonaExtra, @Nombre = Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion;
    IF @NocheAnt IS NULL THROW 50280, N'El tipo de habitación no existe.', 1;
    IF adm.fn_EsJefe(@IdUsuario) = 1
       OR (adm.fn_RequiereAprobacionPrecio(@NocheAnt, @PrecioNoche) = 0 AND adm.fn_RequiereAprobacionPrecio(@ExtraAnt, @PrecioPersonaExtra) = 0)
        RETURN;
    SET @Datos = (SELECT @IdTipoHabitacion AS IdTipoHabitacion, @PrecioNoche AS PrecioNoche, @PrecioPersonaExtra AS PrecioPersonaExtra,
                         @NocheAnt AS PrecioNocheAnterior, @ExtraAnt AS PrecioPersonaExtraAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Tarifa de ', @Nombre, ': noche CRC ', FORMAT(@NocheAnt, 'N2'), ' -> ', FORMAT(@PrecioNoche, 'N2'),
                               '; persona extra CRC ', FORMAT(@ExtraAnt, 'N2'), ' -> ', FORMAT(@PrecioPersonaExtra, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de tarifa registrado en Habitaciones.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Precio de un producto del menú (servicios adicionales, cargos a la habitación, bebidas): misma regla del 15 %
CREATE OR ALTER PROCEDURE coc.sp_SolicitarCambioPrecio
    @IdProducto INT, @Precio DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Anterior DECIMAL(12,2), @Nombre NVARCHAR(80), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    SELECT @Anterior = Precio, @Nombre = Nombre FROM coc.ProductoMenu WHERE IdProducto = @IdProducto;
    IF @Anterior IS NULL THROW 50259, N'El producto no existe.', 1;
    IF adm.fn_EsJefe(@IdUsuario) = 1 OR adm.fn_RequiereAprobacionPrecio(@Anterior, @Precio) = 0 RETURN;
    SET @Datos = (SELECT @IdProducto AS IdProducto, @Precio AS Precio, @Anterior AS PrecioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Precio de ', @Nombre, ': CRC ', FORMAT(@Anterior, 'N2'), ' -> ', FORMAT(@Precio, 'N2')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de precio registrado en Restaurante.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Red de seguridad en la BD para salarios: aunque alguien saltara el backend, un cambio de salario solo pasa si
-- lo hace el Jefe General o si viene de una solicitud aprobada. Sin usuario de sesión (instalación o mantenimiento
-- administrativo) no se bloquea. rh.Empleado ya tenía triggers (EF la tiene declarada con HasTrigger).
-- Las tarifas (hab.TipoHabitacion) y los precios (coc.ProductoMenu) NO llevan trigger: el backend actual los guarda
-- con SaveChanges (OUTPUT), que SQL Server rechaza en tablas con triggers; esa regla la aplican el backend y
-- hab.sp_SolicitarCambioTarifa / coc.sp_SolicitarCambioPrecio
CREATE OR ALTER TRIGGER rh.trg_Empleado_Salario ON rh.Empleado AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @IdUsuario INT = TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT);
    IF @IdUsuario IS NULL OR SESSION_CONTEXT(N'IdSolicitudAprobacion') IS NOT NULL OR adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
               WHERE i.MontoSalario <> d.MontoSalario OR i.TipoSalario <> d.TipoSalario)
        THROW 50268, N'Las modificaciones de salario requieren aprobación del Jefe General.', 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO el bloque marcado 012.)
-- Una devolución mayor al saldo a favor del cliente, o en una reservación cancelada o no presentada, es
-- excepcional: la registra el Jefe General o se pide con res.sp_SolicitarDevolucionExcepcional
CREATE OR ALTER PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    -- 012 (inicio)
    IF @TipoMovimiento = 'REEMBOLSO' AND adm.fn_EsJefe(@IdUsuario) = 0 AND EXISTS (
           SELECT 1 FROM res.Reserva r
           WHERE r.IdReserva = @IdReserva AND r.Estado <> 'EXPIRADA'
             AND (r.Estado IN ('CANCELADA','NO_SHOW') OR @Monto > IIF(r.MontoPagado > r.Total, r.MontoPagado - r.Total, 0)))
        THROW 50277, N'Esta devolución supera el saldo a favor del cliente: solicítela como devolución excepcional para que la apruebe el Jefe General.', 1;
    -- 012 (fin)
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- (Reemplaza la versión de HotelDB_Proyecto.sql/011; agrega SOLO @IdSolicitudAprobacion y el bloque marcado 012.)
-- Con una cancelación excepcional APROBADA se aplica la penalización autorizada (nunca mayor a la de la política)
CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA', @IdSolicitudAprobacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200), @PctExc DECIMAL(5,2);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica VARCHAR(80) COLLATE Modern_Spanish_CI_AS, PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @IdSolicitudAprobacion IS NOT NULL AND @IdClienteSolicitante IS NOT NULL THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        -- 012 (inicio)
        IF @IdSolicitudAprobacion IS NOT NULL
        BEGIN
            SELECT @PctExc = CAST(JSON_VALUE(Datos, '$.PorcentajePenalizacion') AS DECIMAL(5,2))
            FROM adm.SolicitudAprobacion
            WHERE IdSolicitud = @IdSolicitudAprobacion AND Tipo = 'CANCELACION_EXCEPCIONAL' AND IdEntidad = @IdReserva
              AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
            IF @PctExc IS NULL THROW 50278, N'La aprobación indicada no corresponde a esta cancelación o ya se usó.', 1;
            UPDATE @Calc SET PorcentajeAplicado = @PctExc,
                             MontoRetenido = ROUND(MontoPagado * @PctExc / 100, 2),
                             MontoReembolso = MontoPagado - ROUND(MontoPagado * @PctExc / 100, 2)
            WHERE @PctExc < PorcentajeAplicado;
        END
        -- 012 (fin)

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
        SELECT @IdReserva, 'REEMBOLSO', @MetodoReembolso, MontoReembolso, 'CANCELACION', @IdUsuario
        FROM @Calc WHERE MontoReembolso > 0;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', FORMAT(k.MontoPagado, 'N2'), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      FORMAT(k.MontoRetenido, 'N2'), N'). Reembolso: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1, N' Se aplicó el beneficio de cliente frecuente.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT * FROM @Calc;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Paneles y consultas de Aprobaciones
CREATE OR ALTER PROCEDURE adm.sp_PanelAprobaciones @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'APROBACIONES', 'V';
    SELECT ISNULL(SUM(IIF(Estado = 'PENDIENTE', 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(Estado = 'APROBADA', 1, 0)), 0) AS Aprobadas,
           ISNULL(SUM(IIF(Estado = 'RECHAZADA', 1, 0)), 0) AS Rechazadas,
           ISNULL(SUM(IIF(Estado = 'CANCELADA', 1, 0)), 0) AS Canceladas,
           ISNULL(SUM(IIF(Estado <> 'PENDIENTE' AND FechaResolucion >= CAST(SYSDATETIME() AS DATE), 1, 0)), 0) AS ResueltasHoy
    FROM adm.SolicitudAprobacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- @SoloPropias = 1 o sin APROBACIONES:V: solo las solicitudes del usuario
CREATE OR ALTER PROCEDURE adm.sp_ListarSolicitudes
    @IdUsuario INT, @Estado VARCHAR(60) = NULL, @Tipo VARCHAR(30) = NULL, @Desde DATE = NULL, @Hasta DATE = NULL,
    @SoloPropias BIT = 0, @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    IF seg.fn_TienePermiso(@IdUsuario, 'APROBACIONES', 'V') = 0 SET @SoloPropias = 1;
    SELECT COUNT(*) OVER () AS TotalFilas, s.IdSolicitud, s.CodigoSolicitud, s.Tipo, s.Entidad, s.IdEntidad, s.Referencia,
           s.Resumen, s.Motivo, s.Estado, s.SolicitadoPor, CONCAT(ps.Nombre, ' ', ps.Apellidos) AS Solicitante, s.FechaSolicitud,
           s.ResueltoPor, IIF(pr.IdPersona IS NULL, NULL, CONCAT(pr.Nombre, ' ', pr.Apellidos)) AS Resolutor,
           s.FechaResolucion, s.MotivoResolucion, s.FechaEjecucion, s.ResultadoEjecucion
    FROM adm.SolicitudAprobacion s
    JOIN dbo.Persona ps ON ps.IdPersona = s.SolicitadoPor
    LEFT JOIN dbo.Persona pr ON pr.IdPersona = s.ResueltoPor
    WHERE (@SoloPropias = 0 OR s.SolicitadoPor = @IdUsuario)
      AND (@Estado IS NULL OR s.Estado IN (SELECT LTRIM(RTRIM(value)) COLLATE Modern_Spanish_CI_AS FROM STRING_SPLIT(@Estado, ',')))
      AND (@Tipo IS NULL OR s.Tipo = @Tipo)
      AND (@Desde IS NULL OR s.FechaSolicitud >= @Desde)
      AND (@Hasta IS NULL OR s.FechaSolicitud < DATEADD(DAY, 1, @Hasta))
    ORDER BY IIF(s.Estado = 'PENDIENTE', 0, 1), s.FechaSolicitud DESC, s.IdSolicitud DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle con los datos de la operación (JSON). Lo ve APROBACIONES:V o quien la pidió
CREATE OR ALTER PROCEDURE adm.sp_ObtenerSolicitud @IdSolicitud INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM adm.SolicitudAprobacion WHERE IdSolicitud = @IdSolicitud
                   AND (SolicitadoPor = @IdUsuario OR seg.fn_TienePermiso(@IdUsuario, 'APROBACIONES', 'V') = 1))
        THROW 50260, N'La solicitud de aprobación no existe.', 1;
    SELECT s.IdSolicitud, s.CodigoSolicitud, s.Tipo, s.Entidad, s.IdEntidad, s.Referencia, s.Resumen, s.Datos, s.Motivo, s.Estado,
           s.SolicitadoPor, CONCAT(ps.Nombre, ' ', ps.Apellidos) AS Solicitante, s.FechaSolicitud,
           s.ResueltoPor, IIF(pr.IdPersona IS NULL, NULL, CONCAT(pr.Nombre, ' ', pr.Apellidos)) AS Resolutor,
           s.FechaResolucion, s.MotivoResolucion, s.FechaEjecucion, s.ResultadoEjecucion
    FROM adm.SolicitudAprobacion s
    JOIN dbo.Persona ps ON ps.IdPersona = s.SolicitadoPor
    LEFT JOIN dbo.Persona pr ON pr.IdPersona = s.ResueltoPor
    WHERE s.IdSolicitud = @IdSolicitud;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   10. CONFIGURACIÓN GENERAL (CONFIGURACION:V/E). Los cambios de parámetros sensibles los aplica
   el Jefe General directamente o pasan por Aprobaciones
   ===================================================================================== */
CREATE OR ALTER PROCEDURE adm.sp_ObtenerInformacionHotel
AS
BEGIN
    SET NOCOUNT ON;
    SELECT i.NombreHotel, i.Telefono, i.Correo, i.Direccion, i.LogoArchivo, i.FechaModificacion,
           IIF(p.IdPersona IS NULL, NULL, CONCAT(p.Nombre, ' ', p.Apellidos)) AS ModificadoPor
    FROM adm.InformacionHotel i LEFT JOIN dbo.Persona p ON p.IdPersona = i.ModificadoPor
    WHERE i.IdInformacion = 1;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_GuardarInformacionHotel
    @NombreHotel VARCHAR(100), @Telefono VARCHAR(20) = NULL, @Correo VARCHAR(150) = NULL, @Direccion VARCHAR(300) = NULL,
    @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SET @NombreHotel = NULLIF(LTRIM(RTRIM(@NombreHotel)), '');
    IF @NombreHotel IS NULL THROW 50281, N'Indique el nombre del hotel.', 1;
    SET @Telefono = NULLIF(LTRIM(RTRIM(@Telefono)), '');
    SET @Correo = LOWER(NULLIF(LTRIM(RTRIM(@Correo)), ''));
    SET @Direccion = NULLIF(LTRIM(RTRIM(@Direccion)), '');
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.InformacionHotel WITH (UPDLOCK, HOLDLOCK)
        SET NombreHotel = @NombreHotel, Telefono = @Telefono, Correo = @Correo, Direccion = @Direccion,
            FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
        WHERE IdInformacion = 1;
        IF @@ROWCOUNT = 0
            INSERT adm.InformacionHotel(IdInformacion, NombreHotel, Telefono, Correo, Direccion, ModificadoPor)
            VALUES (1, @NombreHotel, @Telefono, @Correo, @Direccion, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Guarda el nombre del archivo del logotipo (la API valida y almacena el archivo). Devuelve el anterior
CREATE OR ALTER PROCEDURE adm.sp_GuardarLogoHotel @LogoArchivo VARCHAR(100), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Anterior VARCHAR(100);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF NOT EXISTS (SELECT 1 FROM adm.InformacionHotel WHERE IdInformacion = 1)
        THROW 50282, N'Guarde primero la información del hotel.', 1;
    SELECT @Anterior = LogoArchivo FROM adm.InformacionHotel WHERE IdInformacion = 1;
    UPDATE adm.InformacionHotel SET LogoArchivo = @LogoArchivo, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
    WHERE IdInformacion = 1;
    SELECT @Anterior AS LogoAnterior;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarParametros @IdUsuario INT, @Categoria VARCHAR(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT p.Clave, p.Valor, p.Descripcion, p.Categoria, p.Sensible, p.ValorMinimo, p.ValorMaximo,
           s.CodigoSolicitud AS SolicitudPendiente
    FROM dbo.Parametro p
    LEFT JOIN adm.SolicitudAprobacion s ON s.Tipo = 'CAMBIO_PARAMETRO' AND s.Referencia = p.Clave AND s.Estado = 'PENDIENTE'
    WHERE @Categoria IS NULL OR p.Categoria = @Categoria
    ORDER BY p.Categoria, p.Clave;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Parámetro no sensible (o cambiado por el Jefe General): se guarda y @IdSolicitud queda NULL.
-- Parámetro sensible cambiado por otro usuario: se crea la solicitud y el valor no cambia todavía
CREATE OR ALTER PROCEDURE adm.sp_ActualizarParametro
    @Clave VARCHAR(50), @Valor DECIMAL(18,4), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Actual DECIMAL(18,4), @Sensible BIT, @Min DECIMAL(18,4), @Max DECIMAL(18,4), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SELECT @Actual = Valor, @Sensible = Sensible, @Min = ValorMinimo, @Max = ValorMaximo FROM dbo.Parametro WHERE Clave = @Clave;
    IF @Actual IS NULL THROW 50283, N'El parámetro no existe.', 1;
    IF @Valor IS NULL OR @Valor < 0 OR (@Min IS NOT NULL AND @Valor < @Min) OR (@Max IS NOT NULL AND @Valor > @Max)
    BEGIN
        SET @msg = CONCAT(N'Valor fuera de rango para ', @Clave,
                          IIF(@Min IS NULL, N'', CONCAT(N' (mínimo ', FORMAT(@Min, '0.####'), N')')),
                          IIF(@Max IS NULL, N'', CONCAT(N' (máximo ', FORMAT(@Max, '0.####'), N')')), N'.');
        THROW 50284, @msg, 1;
    END
    IF @Valor = @Actual RETURN;
    BEGIN TRY
        BEGIN TRAN;
        IF @Sensible = 1 AND adm.fn_EsJefe(@IdUsuario) = 0
        BEGIN
            SET @Datos = (SELECT @Clave AS Clave, @Valor AS Valor, @Actual AS ValorAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            SET @Resumen = CONCAT('Parámetro ', @Clave, ': ', FORMAT(@Actual, '0.####'), ' -> ', FORMAT(@Valor, '0.####'));
            SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio registrado en Configuración general.');
            EXEC adm.sp_CrearSolicitud 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        END
        ELSE
            UPDATE dbo.Parametro SET Valor = @Valor WHERE Clave = @Clave;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarHorarios @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT s.Servicio, h.HoraApertura, h.HoraCierre, CAST(ISNULL(h.Activo, 0) AS BIT) AS Activo, h.FechaModificacion,
           adm.fn_ServicioAbierto(s.Servicio) AS AbiertoAhora
    FROM (VALUES ('RECEPCION'), ('RESTAURANTE'), ('COCTELERIA'), ('SERVICIO_HABITACION'), ('PISCINA'), ('PARQUEO')) s(Servicio)
    LEFT JOIN adm.HorarioServicio h ON h.Servicio = s.Servicio
    ORDER BY s.Servicio;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Activo = 0 quita la restricción de horario del servicio
CREATE OR ALTER PROCEDURE adm.sp_GuardarHorario
    @Servicio VARCHAR(20), @HoraApertura TIME(0), @HoraCierre TIME(0), @Activo BIT = 1, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @HoraApertura IS NULL OR @HoraCierre IS NULL OR @HoraApertura = @HoraCierre
        THROW 50285, N'Indique horas de apertura y cierre distintas.', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.HorarioServicio WITH (UPDLOCK, HOLDLOCK)
        SET HoraApertura = @HoraApertura, HoraCierre = @HoraCierre, Activo = @Activo,
            FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario
        WHERE Servicio = @Servicio;
        IF @@ROWCOUNT = 0
            INSERT adm.HorarioServicio(Servicio, HoraApertura, HoraCierre, Activo, ModificadoPor)
            VALUES (@Servicio, @HoraApertura, @HoraCierre, @Activo, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarPreferenciasNotificacion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT t.Tipo, t.Descripcion, CAST(ISNULL(p.Activa, 1) AS BIT) AS Activa, p.FechaModificacion
    FROM (VALUES ('RESERVA_CREADA', 'Reservación registrada'), ('RESERVA_CONFIRMADA', 'Anticipo recibido / reservación confirmada'),
                 ('RESERVA_CANCELADA', 'Reservación cancelada'), ('RESERVA_EXPIRADA', 'Reservación expirada sin anticipo'),
                 ('CAMBIO_RESERVA', 'Cambios en la reservación'), ('ABONO_VENCIDO', 'Abono vencido')) t(Tipo, Descripcion)
    LEFT JOIN adm.PreferenciaNotificacion p ON p.Tipo = t.Tipo
    ORDER BY t.Tipo;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Recuperación de contraseña y comprobantes electrónicos no se pueden desactivar (el CHECK lo impide)
CREATE OR ALTER PROCEDURE adm.sp_GuardarPreferenciaNotificacion @Tipo VARCHAR(30), @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @Tipo NOT IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO')
        THROW 50286, N'Ese tipo de correo no se puede desactivar (seguridad o comprobantes electrónicos).', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.PreferenciaNotificacion WITH (UPDLOCK, HOLDLOCK)
        SET Activa = @Activa, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario WHERE Tipo = @Tipo;
        IF @@ROWCOUNT = 0
            INSERT adm.PreferenciaNotificacion(Tipo, Activa, ModificadoPor) VALUES (@Tipo, @Activa, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   11. COTIZACIONES: propuesta de precio. NO bloquea habitaciones ni garantiza disponibilidad.
   Convertirla en reservación usa res.sp_CrearReserva (vuelve a verificar disponibilidad y tarifas
   vigentes, aplica el bloqueo temporal y el anticipo). Estado "VENCIDA" se calcula por la fecha
   ===================================================================================== */
IF OBJECT_ID('res.Cotizacion', 'U') IS NULL
BEGIN
    CREATE TABLE res.Cotizacion(
        IdCotizacion       INT IDENTITY(1,1) CONSTRAINT PK_Cotizacion PRIMARY KEY,
        CodigoCotizacion   AS ('COT-' + RIGHT('0000000' + CAST(IdCotizacion AS VARCHAR(10)), 7)) COLLATE Modern_Spanish_CI_AS PERSISTED,
        IdCliente          INT NULL CONSTRAINT FK_Cotizacion_Cliente REFERENCES res.Cliente(IdCliente),
        NombreCliente      VARCHAR(160) COLLATE Modern_Spanish_CI_AS NOT NULL,
        Telefono           VARCHAR(20) COLLATE Modern_Spanish_CI_AS NULL,
        Correo             VARCHAR(150) COLLATE Modern_Spanish_CI_AS NULL CONSTRAINT CK_Cotizacion_Correo CHECK (Correo IS NULL OR Correo LIKE '%_@_%._%'),
        FechaEntrada       DATE NOT NULL,
        FechaSalida        DATE NOT NULL,
        IdDescuento        INT NULL CONSTRAINT FK_Cotizacion_Descuento REFERENCES res.Descuento(IdDescuento),
        Subtotal           DECIMAL(12,2) NOT NULL,     -- hospedaje con ajuste de temporada
        MontoDescuento     DECIMAL(12,2) NOT NULL,
        SubtotalServicios  DECIMAL(12,2) NOT NULL,
        CargoServicio      DECIMAL(12,2) NOT NULL,
        MontoImpuesto      DECIMAL(12,2) NOT NULL,
        Total              DECIMAL(12,2) NOT NULL,
        PorcentajeAnticipo DECIMAL(5,2)  NOT NULL,
        Anticipo           DECIMAL(12,2) NOT NULL,     -- sobre el hospedaje, igual que la reservación
        Estado             VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT DF_Cotizacion_Estado DEFAULT 'PENDIENTE'
                           CONSTRAINT CK_Cotizacion_Estado CHECK (Estado IN ('PENDIENTE','ACEPTADA','RECHAZADA')),
        FechaVencimiento   DATE NOT NULL,
        IdReserva          INT NULL CONSTRAINT FK_Cotizacion_Reserva REFERENCES res.Reserva(IdReserva),
        Observaciones      VARCHAR(500) COLLATE Modern_Spanish_CI_AS NULL,
        MotivoRechazo      VARCHAR(300) COLLATE Modern_Spanish_CI_AS NULL,
        CreadoPor          INT NOT NULL CONSTRAINT FK_Cotizacion_Creador REFERENCES seg.Usuario(IdUsuario),
        FechaCreacion      DATETIME2(0) NOT NULL CONSTRAINT DF_Cotizacion_Fecha DEFAULT SYSDATETIME(),
        ModificadoPor      INT NULL CONSTRAINT FK_Cotizacion_Modifica REFERENCES seg.Usuario(IdUsuario),
        FechaModificacion  DATETIME2(0) NULL,
        RowVer             ROWVERSION,
        CONSTRAINT CK_Cotizacion_Fechas  CHECK (FechaSalida > FechaEntrada),
        CONSTRAINT CK_Cotizacion_Montos  CHECK (Subtotal >= 0 AND MontoDescuento >= 0 AND SubtotalServicios >= 0 AND CargoServicio >= 0
                                               AND MontoImpuesto >= 0 AND Total >= 0 AND Anticipo >= 0),
        CONSTRAINT CK_Cotizacion_Aceptada CHECK ((Estado = 'ACEPTADA' AND IdReserva IS NOT NULL) OR (Estado <> 'ACEPTADA' AND IdReserva IS NULL)),
        CONSTRAINT CK_Cotizacion_Rechazo  CHECK (Estado <> 'RECHAZADA' OR MotivoRechazo IS NOT NULL));
    CREATE UNIQUE INDEX UX_Cotizacion_Reserva ON res.Cotizacion(IdReserva) WHERE IdReserva IS NOT NULL;
    CREATE INDEX IX_Cotizacion_Estado ON res.Cotizacion(Estado, FechaVencimiento);
    CREATE INDEX IX_Cotizacion_Fecha ON res.Cotizacion(FechaCreacion);
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('res.CotizacionHabitacion', 'U') IS NULL
    CREATE TABLE res.CotizacionHabitacion(
        IdLinea             INT IDENTITY(1,1) CONSTRAINT PK_CotizacionHabitacion PRIMARY KEY,
        IdCotizacion        INT NOT NULL CONSTRAINT FK_CotizacionHab_Cotizacion REFERENCES res.Cotizacion(IdCotizacion),
        IdTipoHabitacion    INT NOT NULL CONSTRAINT FK_CotizacionHab_Tipo REFERENCES hab.TipoHabitacion(IdTipoHabitacion),
        Cantidad            TINYINT NOT NULL CONSTRAINT CK_CotizacionHab_Cantidad CHECK (Cantidad BETWEEN 1 AND 20),
        Adultos             TINYINT NOT NULL,          -- por habitación
        Ninos               TINYINT NOT NULL,
        Noches              SMALLINT NOT NULL,
        PrecioNochePromedio DECIMAL(12,2) NOT NULL,
        Subtotal            DECIMAL(12,2) NOT NULL,    -- todas las habitaciones de la línea
        CONSTRAINT CK_CotizacionHab_Personas CHECK (Adultos >= 1 AND Adultos + Ninos <= 8));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF OBJECT_ID('res.CotizacionServicio', 'U') IS NULL
    CREATE TABLE res.CotizacionServicio(
        IdCotizacionServicio INT IDENTITY(1,1) CONSTRAINT PK_CotizacionServicio PRIMARY KEY,
        IdCotizacion         INT NOT NULL CONSTRAINT FK_CotizacionServ_Cotizacion REFERENCES res.Cotizacion(IdCotizacion),
        IdProducto           INT NOT NULL CONSTRAINT FK_CotizacionServ_Producto REFERENCES coc.ProductoMenu(IdProducto),
        Cantidad             SMALLINT NOT NULL CONSTRAINT CK_CotizacionServ_Cantidad CHECK (Cantidad BETWEEN 1 AND 500),
        PrecioUnitario       DECIMAL(12,2) NOT NULL,
        Subtotal             AS (CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) PERSISTED,
        CONSTRAINT UQ_CotizacionServicio UNIQUE (IdCotizacion, IdProducto));
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Calcula (@SoloCalcular = 1: devuelve resumen, habitaciones y servicios sin guardar) o guarda una cotización.
-- @Habitaciones (JSON): [{"IdTipoHabitacion":2,"Cantidad":1,"Adultos":2,"Ninos":1}]   (personas por habitación)
-- @Servicios    (JSON): [{"IdProducto":5,"Cantidad":2}]
CREATE OR ALTER PROCEDURE res.sp_GuardarCotizacion
    @IdCotizacion INT = NULL, @IdCliente INT = NULL, @NombreCliente VARCHAR(160) = NULL, @Telefono VARCHAR(20) = NULL,
    @Correo VARCHAR(150) = NULL, @FechaEntrada DATE, @FechaSalida DATE, @Habitaciones VARCHAR(MAX), @Servicios VARCHAR(MAX) = NULL,
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @SoloCalcular BIT = 0, @IdUsuario INT,
    @IdCotizacionGuardada INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Lin TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdTipoHabitacion INT, Cantidad INT, Adultos INT, Ninos INT,
                        Noches INT NULL, Monto DECIMAL(12,2) NULL);
    DECLARE @Serv TABLE (IdProducto INT PRIMARY KEY, Cantidad INT NOT NULL, PrecioUnitario DECIMAL(12,2) NULL);
    DECLARE @Noches INT = DATEDIFF(DAY, @FechaEntrada, @FechaSalida), @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT,
            @Sub DECIMAL(12,2), @Desc DECIMAL(12,2), @SubServ DECIMAL(12,2), @Cargo DECIMAL(12,2), @Imp DECIMAL(12,2),
            @Total DECIMAL(12,2), @PctAnt DECIMAL(5,2) = dbo.fn_Param('PCT_ANTICIPO'), @Anticipo DECIMAL(12,2),
            @IVA DECIMAL(9,4) = dbo.fn_Param('PCT_IVA'), @PctServ DECIMAL(9,4) = dbo.fn_Param('PCT_SERVICIO'),
            @Vence DATE, @EstadoActual VARCHAR(10);

    IF @IdCotizacion IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'C';
    ELSE EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;

    -- Cliente: registrado (se toman sus datos) o prospecto con nombre y contacto
    IF @IdCliente IS NOT NULL
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
            THROW 50005, N'Cliente inexistente o inactivo.', 1;
        SELECT @NombreCliente = ISNULL(NULLIF(LTRIM(RTRIM(@NombreCliente)), ''), CONCAT(Nombre, ' ', Apellidos)),
               @Telefono = ISNULL(NULLIF(LTRIM(RTRIM(@Telefono)), ''), Telefono),
               @Correo = ISNULL(NULLIF(LTRIM(RTRIM(@Correo)), ''), Correo)
        FROM dbo.Persona WHERE IdPersona = @IdCliente;
    END
    SET @NombreCliente = NULLIF(LTRIM(RTRIM(@NombreCliente)), '');
    SET @Telefono = NULLIF(LTRIM(RTRIM(@Telefono)), '');
    SET @Correo = LOWER(NULLIF(LTRIM(RTRIM(@Correo)), ''));
    IF @NombreCliente IS NULL THROW 50296, N'Indique el nombre del cliente.', 1;

    -- Habitaciones
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50291, N'Agregue al menos un tipo de habitación.', 1;
    INSERT @Lin(IdTipoHabitacion, Cantidad, Adultos, Ninos)
    SELECT IdTipoHabitacion, ISNULL(Cantidad, 1), Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdTipoHabitacion INT, Cantidad INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Lin) OR (SELECT COUNT(*) FROM @Lin) > 20 THROW 50291, N'Agregue entre 1 y 20 líneas de habitaciones.', 1;
    IF EXISTS (SELECT 1 FROM @Lin WHERE Cantidad NOT BETWEEN 1 AND 20 OR Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50292, N'Cada línea necesita de 1 a 20 habitaciones, al menos un adulto y máximo 8 personas por habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Lin l LEFT JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion
               WHERE t.IdTipoHabitacion IS NULL OR t.Activo = 0 OR l.Adultos + l.Ninos > t.CapacidadMaxima)
        THROW 50293, N'Un tipo de habitación no existe, está inactivo o no admite esa cantidad de personas.', 1;
    UPDATE @Lin SET Noches = @Noches,
                    Monto = hab.fn_CotizarHospedaje(IdTipoHabitacion, @FechaEntrada, @FechaSalida, Adultos + Ninos) * Cantidad;

    -- Servicios adicionales (productos del menú a precio vigente)
    IF @Servicios IS NOT NULL AND LTRIM(RTRIM(@Servicios)) NOT IN ('', '[]')
    BEGIN
        IF ISJSON(@Servicios) = 0 THROW 50298, N'Detalle de servicios inválido.', 1;
        INSERT @Serv(IdProducto, Cantidad)
        SELECT IdProducto, SUM(Cantidad) FROM OPENJSON(@Servicios) WITH (IdProducto INT, Cantidad INT)
        WHERE IdProducto IS NOT NULL GROUP BY IdProducto;
        IF EXISTS (SELECT 1 FROM @Serv WHERE Cantidad NOT BETWEEN 1 AND 500)
            THROW 50298, N'La cantidad de cada servicio debe estar entre 1 y 500.', 1;
        UPDATE s SET PrecioUnitario = p.Precio FROM @Serv s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto;
        IF EXISTS (SELECT 1 FROM @Serv WHERE PrecioUnitario IS NULL) THROW 50259, N'El producto no existe.', 1;
    END

    -- Descuento: código promocional y/o cliente frecuente, el que más rebaje (igual que la reservación)
    SELECT @Sub = ISNULL(SUM(Monto), 0) FROM @Lin;
    IF NULLIF(LTRIM(RTRIM(@CodigoDescuento)), '') IS NOT NULL
    BEGIN
        SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = LTRIM(RTRIM(@CodigoDescuento)) AND Clase = 'PROMOCION';
        IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
            THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
    END
    IF @IdCliente IS NOT NULL
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
    SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                       WHEN @IdDescFrec IS NULL THEN @IdDescCodigo
                       WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                       ELSE @IdDescCodigo END;

    SET @Desc = ISNULL(res.fn_MontoDescuento(@IdDesc, @Sub), 0);
    SELECT @SubServ = ISNULL(SUM(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))), 0) FROM @Serv;
    SET @Cargo = ROUND(@SubServ * @PctServ / 100, 2);
    SET @Imp = ROUND((@Sub - @Desc) * @IVA / 100, 2) + ROUND(@SubServ * @IVA / 100, 2);
    SET @Total = @Sub - @Desc + @SubServ + @Cargo + @Imp;
    SET @Anticipo = ROUND((@Sub - @Desc + ROUND((@Sub - @Desc) * @IVA / 100, 2)) * @PctAnt / 100, 2);
    SET @Vence = DATEADD(DAY, CAST(ISNULL(dbo.fn_Param('DIAS_VIGENCIA_COTIZACION'), 7) AS INT), CAST(SYSDATETIME() AS DATE));
    IF @Vence > @FechaEntrada SET @Vence = @FechaEntrada;

    IF @SoloCalcular = 1
    BEGIN
        SELECT @Noches AS Noches, (SELECT SUM(Cantidad * Adultos) FROM @Lin) AS Adultos, (SELECT SUM(Cantidad * Ninos) FROM @Lin) AS Ninos,
               (SELECT SUM(Cantidad) FROM @Lin) AS Habitaciones, @Sub AS Subtotal, d.Nombre AS Descuento, @Desc AS MontoDescuento,
               @SubServ AS SubtotalServicios, @Cargo AS CargoServicio, @Imp AS MontoImpuesto, @Total AS Total,
               @PctAnt AS PorcentajeAnticipo, @Anticipo AS Anticipo, @Vence AS FechaVencimiento
        FROM (SELECT 1 AS x) u LEFT JOIN res.Descuento d ON d.IdDescuento = @IdDesc;
        SELECT l.IdTipoHabitacion, t.Nombre AS TipoHabitacion, CAST(l.Cantidad AS TINYINT) AS Cantidad, CAST(l.Adultos AS TINYINT) AS Adultos,
               CAST(l.Ninos AS TINYINT) AS Ninos, CAST(l.Noches AS SMALLINT) AS Noches,
               CAST(ROUND(l.Monto / l.Cantidad / NULLIF(l.Noches, 0), 2) AS DECIMAL(12,2)) AS PrecioNochePromedio, l.Monto AS Subtotal,
               (SELECT COUNT(*) FROM hab.Habitacion h WHERE h.IdTipoHabitacion = l.IdTipoHabitacion AND h.Activa = 1
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1) AS DisponiblesAhora
        FROM @Lin l JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion ORDER BY l.Fila;
        SELECT s.IdProducto, p.Nombre AS Producto, CAST(s.Cantidad AS SMALLINT) AS Cantidad, s.PrecioUnitario,
               CAST(s.Cantidad * s.PrecioUnitario AS DECIMAL(12,2)) AS Subtotal
        FROM @Serv s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto ORDER BY p.Nombre;
        RETURN;
    END

    BEGIN TRY
        BEGIN TRAN;
        IF @IdCotizacion IS NULL
        BEGIN
            INSERT res.Cotizacion(IdCliente, NombreCliente, Telefono, Correo, FechaEntrada, FechaSalida, IdDescuento, Subtotal, MontoDescuento,
                                  SubtotalServicios, CargoServicio, MontoImpuesto, Total, PorcentajeAnticipo, Anticipo, FechaVencimiento,
                                  Observaciones, CreadoPor)
            VALUES (@IdCliente, @NombreCliente, @Telefono, @Correo, @FechaEntrada, @FechaSalida, @IdDesc, @Sub, @Desc,
                    @SubServ, @Cargo, @Imp, @Total, @PctAnt, @Anticipo, @Vence, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
            SET @IdCotizacionGuardada = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            SELECT @EstadoActual = Estado FROM res.Cotizacion WITH (UPDLOCK, HOLDLOCK) WHERE IdCotizacion = @IdCotizacion;
            IF @EstadoActual IS NULL THROW 50290, N'La cotización no existe.', 1;
            IF @EstadoActual <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada: no se puede editar.', 1;
            -- Editar recalcula precios vigentes y renueva la vigencia
            UPDATE res.Cotizacion
            SET IdCliente = @IdCliente, NombreCliente = @NombreCliente, Telefono = @Telefono, Correo = @Correo,
                FechaEntrada = @FechaEntrada, FechaSalida = @FechaSalida, IdDescuento = @IdDesc, Subtotal = @Sub,
                MontoDescuento = @Desc, SubtotalServicios = @SubServ, CargoServicio = @Cargo, MontoImpuesto = @Imp, Total = @Total,
                PorcentajeAnticipo = @PctAnt, Anticipo = @Anticipo, FechaVencimiento = @Vence,
                Observaciones = NULLIF(LTRIM(RTRIM(@Observaciones)), ''), ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
            WHERE IdCotizacion = @IdCotizacion;
            DELETE FROM res.CotizacionHabitacion WHERE IdCotizacion = @IdCotizacion;   -- líneas de la propuesta, no reservaciones
            DELETE FROM res.CotizacionServicio WHERE IdCotizacion = @IdCotizacion;
            SET @IdCotizacionGuardada = @IdCotizacion;
        END
        INSERT res.CotizacionHabitacion(IdCotizacion, IdTipoHabitacion, Cantidad, Adultos, Ninos, Noches, PrecioNochePromedio, Subtotal)
        SELECT @IdCotizacionGuardada, IdTipoHabitacion, Cantidad, Adultos, Ninos, Noches,
               CAST(ROUND(Monto / Cantidad / NULLIF(Noches, 0), 2) AS DECIMAL(12,2)), Monto
        FROM @Lin ORDER BY Fila;
        INSERT res.CotizacionServicio(IdCotizacion, IdProducto, Cantidad, PrecioUnitario)
        SELECT @IdCotizacionGuardada, IdProducto, Cantidad, PrecioUnitario FROM @Serv;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_RechazarCotizacion @IdCotizacion INT, @Motivo VARCHAR(300), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    SET @Motivo = NULLIF(LTRIM(RTRIM(@Motivo)), '');
    IF @Motivo IS NULL THROW 50297, N'Indique el motivo del rechazo.', 1;
    UPDATE res.Cotizacion SET Estado = 'RECHAZADA', MotivoRechazo = @Motivo, ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
    WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM res.Cotizacion WHERE IdCotizacion = @IdCotizacion) THROW 50290, N'La cotización no existe.', 1;
        THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
    END
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- El cliente acepta: se crea la reservación por el proceso normal (PENDIENTE, bloqueo temporal y anticipo).
-- Si ya no hay disponibilidad, res.sp_CrearReserva lo rechaza y la cotización sigue PENDIENTE
CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- EstadoVigente: PENDIENTE con fecha de vencimiento pasada = VENCIDA
CREATE OR ALTER PROCEDURE res.sp_PanelCotizaciones @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SELECT COUNT(*) AS Creadas,
           ISNULL(SUM(IIF(Estado = 'PENDIENTE' AND FechaVencimiento >= @Hoy, 1, 0)), 0) AS Pendientes,
           ISNULL(SUM(IIF(Estado = 'ACEPTADA', 1, 0)), 0) AS Aceptadas,
           ISNULL(SUM(IIF(Estado = 'PENDIENTE' AND FechaVencimiento < @Hoy, 1, 0)), 0) AS Vencidas,
           ISNULL(SUM(IIF(Estado = 'RECHAZADA', 1, 0)), 0) AS Rechazadas,
           ISNULL(SUM(IIF(FechaCreacion >= DATEFROMPARTS(YEAR(@Hoy), MONTH(@Hoy), 1), 1, 0)), 0) AS CreadasEsteMes
    FROM res.Cotizacion;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ListarCotizaciones
    @IdUsuario INT, @Estado VARCHAR(10) = NULL, @Texto VARCHAR(60) = NULL, @Desde DATE = NULL, @Hasta DATE = NULL,
    @Pagina INT = 1, @Tamano INT = 50
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    SELECT COUNT(*) OVER () AS TotalFilas, c.IdCotizacion, c.CodigoCotizacion, c.IdCliente, c.NombreCliente, c.Telefono, c.Correo,
           c.FechaCreacion, c.FechaEntrada, c.FechaSalida, c.Total, c.Anticipo, c.Estado,
           IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) AS EstadoVigente,
           c.FechaVencimiento, c.IdReserva, r.CodigoReserva, CONCAT(p.Nombre, ' ', p.Apellidos) AS CreadoPor
    FROM res.Cotizacion c
    LEFT JOIN res.Reserva r ON r.IdReserva = c.IdReserva
    JOIN dbo.Persona p ON p.IdPersona = c.CreadoPor
    WHERE (@Estado IS NULL OR IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) = @Estado)
      AND (@Texto IS NULL OR c.CodigoCotizacion LIKE CONCAT('%', @Texto, '%') OR c.NombreCliente LIKE CONCAT('%', @Texto, '%')
           OR c.Correo LIKE CONCAT('%', @Texto, '%') OR c.Telefono LIKE CONCAT('%', @Texto, '%'))
      AND (@Desde IS NULL OR c.FechaCreacion >= @Desde)
      AND (@Hasta IS NULL OR c.FechaCreacion < DATEADD(DAY, 1, @Hasta))
    ORDER BY c.FechaCreacion DESC, c.IdCotizacion DESC
    OFFSET (IIF(@Pagina < 1, 0, @Pagina - 1) * @Tamano) ROWS FETCH NEXT @Tamano ROWS ONLY;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
-- Detalle (para ver y para el PDF): encabezado, habitaciones y servicios (tres resultados)
CREATE OR ALTER PROCEDURE res.sp_ObtenerCotizacion @IdCotizacion INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Hoy DATE = CAST(SYSDATETIME() AS DATE), @Entrada DATE, @Salida DATE;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'V';
    SELECT @Entrada = FechaEntrada, @Salida = FechaSalida FROM res.Cotizacion WHERE IdCotizacion = @IdCotizacion;
    IF @Entrada IS NULL THROW 50290, N'La cotización no existe.', 1;
    SELECT c.IdCotizacion, c.CodigoCotizacion, c.IdCliente, c.NombreCliente, c.Telefono, c.Correo, c.FechaEntrada, c.FechaSalida,
           DATEDIFF(DAY, c.FechaEntrada, c.FechaSalida) AS Noches,
           (SELECT SUM(Cantidad * Adultos) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Adultos,
           (SELECT SUM(Cantidad * Ninos) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Ninos,
           (SELECT SUM(Cantidad) FROM res.CotizacionHabitacion WHERE IdCotizacion = c.IdCotizacion) AS Habitaciones,
           c.Subtotal, d.Nombre AS Descuento, c.MontoDescuento, c.SubtotalServicios, c.CargoServicio, c.MontoImpuesto, c.Total,
           c.PorcentajeAnticipo, c.Anticipo, c.Estado,
           IIF(c.Estado = 'PENDIENTE' AND c.FechaVencimiento < @Hoy, 'VENCIDA', c.Estado) AS EstadoVigente,
           c.FechaVencimiento, c.IdReserva, r.CodigoReserva, c.Observaciones, c.MotivoRechazo,
           CONCAT(p.Nombre, ' ', p.Apellidos) AS CreadoPor, c.FechaCreacion, c.FechaModificacion
    FROM res.Cotizacion c
    LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento
    LEFT JOIN res.Reserva r ON r.IdReserva = c.IdReserva
    JOIN dbo.Persona p ON p.IdPersona = c.CreadoPor
    WHERE c.IdCotizacion = @IdCotizacion;
    SELECT l.IdTipoHabitacion, t.Nombre AS TipoHabitacion, l.Cantidad, l.Adultos, l.Ninos, l.Noches, l.PrecioNochePromedio, l.Subtotal,
           (SELECT COUNT(*) FROM hab.Habitacion h WHERE h.IdTipoHabitacion = l.IdTipoHabitacion AND h.Activa = 1
              AND res.fn_HabitacionDisponible(h.IdHabitacion, @Entrada, @Salida, NULL) = 1) AS DisponiblesAhora
    FROM res.CotizacionHabitacion l JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = l.IdTipoHabitacion
    WHERE l.IdCotizacion = @IdCotizacion ORDER BY l.IdLinea;
    SELECT s.IdProducto, p.Nombre AS Producto, s.Cantidad, s.PrecioUnitario, s.Subtotal
    FROM res.CotizacionServicio s JOIN coc.ProductoMenu p ON p.IdProducto = s.IdProducto
    WHERE s.IdCotizacion = @IdCotizacion ORDER BY p.Nombre;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
/* =====================================================================================
   12. PERMISOS DE rol_api SOBRE LO NUEVO (no cambia ningún permiso existente)
   - adm: solo EXECUTE; lecturas y escrituras únicamente por procedimientos.
   - Tablas nuevas en hab/res/coc: heredan SELECT de esquema y DENY DELETE; no tienen INSERT/UPDATE
     directo, se escriben solo por procedimientos.
   ===================================================================================== */
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    GRANT EXECUTE ON SCHEMA::adm TO rol_api;
    DENY SELECT, INSERT, UPDATE, DELETE ON SCHEMA::adm TO rol_api;
    DENY EXECUTE ON adm.sp_CrearSolicitud TO rol_api;       -- internos: solo los llaman otros procedimientos
    DENY EXECUTE ON adm.sp_EjecutarSolicitud TO rol_api;
    DENY EXECUTE ON coc.sp_AvanzarPedidoBar TO rol_api;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

/* =====================================================================================
   13. VERIFICACIÓN, VERSIÓN Y CONFIRMACIÓN
   ===================================================================================== */
DECLARE @faltan NVARCHAR(MAX) = (
    SELECT STRING_AGG(v.Nombre, ', ') FROM (VALUES
        ('adm.SolicitudAprobacion'), ('adm.InformacionHotel'), ('adm.HorarioServicio'), ('adm.PreferenciaNotificacion'),
        ('hab.EspacioParqueo'), ('hab.EstanciaParqueo'), ('hab.IncidenteParqueo'), ('hab.Limpieza'),
        ('hab.SolicitudMantenimiento'), ('hab.NotaMantenimiento'), ('coc.PreparacionBar'),
        ('res.Cotizacion'), ('res.CotizacionHabitacion'), ('res.CotizacionServicio'),
        ('adm.sp_ResolverSolicitud'), ('adm.sp_EjecutarSolicitud'), ('adm.sp_CrearSolicitud'), ('adm.sp_ActualizarParametro'),
        ('hab.sp_RegistrarEntradaParqueo'), ('hab.sp_RegistrarSalidaParqueo'), ('hab.sp_IniciarLimpieza'), ('hab.sp_FinalizarLimpieza'),
        ('hab.sp_ReportarMantenimiento'), ('hab.sp_FinalizarReparacion'), ('coc.sp_IniciarPreparacionBar'), ('coc.sp_MarcarListoBar'),
        ('res.sp_GuardarCotizacion'), ('res.sp_ConvertirCotizacion'), ('rh.trg_Empleado_Salario'), ('adm.trg_SolicitudAprobacion_Control'),
        ('dbo.trg_ColaCorreo_Preferencias')) v(Nombre)
    WHERE OBJECT_ID(v.Nombre) IS NULL);
IF @faltan IS NOT NULL
BEGIN
    DECLARE @m1 NVARCHAR(MAX) = CONCAT(N'012 incompleta, no se confirma. Faltan: ', @faltan);
    THROW 51210, @m1, 1;
END
IF COL_LENGTH('coc.Pedido', 'Destino') IS NULL OR COL_LENGTH('coc.CategoriaMenu', 'Area') IS NULL OR COL_LENGTH('dbo.Parametro', 'Sensible') IS NULL
    THROW 51211, N'012 incompleta: faltan columnas nuevas.', 1;
IF NOT EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('res.sp_CancelarReserva') AND name = '@IdSolicitudAprobacion')
   OR NOT EXISTS (SELECT 1 FROM sys.parameters WHERE object_id = OBJECT_ID('coc.sp_CrearPedido') AND name = '@SoloBar')
    THROW 51212, N'012 incompleta: los procedimientos ampliados no tienen sus parámetros nuevos.', 1;
IF (SELECT COUNT(*) FROM seg.Modulo WHERE Codigo IN ('PARQUEO','LIMPIEZA','MANTENIMIENTO','COCTELERIA','APROBACIONES','CONFIGURACION','COTIZACIONES')) <> 7
   OR (SELECT COUNT(*) FROM seg.Rol WHERE Codigo IN ('PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')) <> 4
    THROW 51213, N'012 incompleta: faltan módulos o roles.', 1;
-- Ningún dato existente cambió (conteos y huellas de precios, salarios y parámetros)
IF EXISTS (SELECT 1 FROM #Control012 c
           WHERE c.Habitaciones <> (SELECT COUNT(*) FROM hab.Habitacion) OR c.Reservas <> (SELECT COUNT(*) FROM res.Reserva)
              OR c.Pagos <> (SELECT COUNT(*) FROM res.Pago) OR c.Facturas <> (SELECT COUNT(*) FROM fac.Factura)
              OR c.Empleados <> (SELECT COUNT(*) FROM rh.Empleado) OR c.Usuarios <> (SELECT COUNT(*) FROM seg.Usuario)
              OR c.UsuarioRoles <> (SELECT COUNT(*) FROM seg.UsuarioRol) OR c.Pedidos <> (SELECT COUNT(*) FROM coc.Pedido)
              OR ISNULL(c.HuellaTarifas, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdTipoHabitacion, PrecioNoche, PrecioPersonaExtra)) FROM hab.TipoHabitacion), 0)
              OR ISNULL(c.HuellaSalarios, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdEmpleado, TipoSalario, MontoSalario)) FROM rh.Empleado), 0)
              OR ISNULL(c.HuellaPrecios, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(IdProducto, Precio)) FROM coc.ProductoMenu), 0)
              OR ISNULL(c.HuellaParametros, 0) <> ISNULL((SELECT CHECKSUM_AGG(CHECKSUM(Clave, Valor)) FROM dbo.Parametro
                                                          WHERE Clave IN (SELECT Clave FROM #Parametros012)), 0))
    THROW 51214, N'012 se detuvo: cambió un dato existente que debía conservarse.', 1;

INSERT dbo.VersionEsquema(Version, Nombre)
VALUES (12, N'Parqueo, limpieza, mantenimiento, coctelería, aprobaciones, configuración general y cotizaciones');
COMMIT;
PRINT N'012 aplicada y confirmada.';
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/013_CheckIn_Pago_Completo.sql
-- =====================================================================
/* 013 — Pago completo antes del check-in.
   Requiere la versión 012. No actualiza reservaciones ni pagos existentes.
   Ejecutar con sqlcmd -b en una sola conexión; el procedimiento y el registro de versión
   forman una transacción. Una ejecución posterior, con 013 registrada, no hace cambios. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF DB_NAME() <> N'HotelDB'
    THROW 51300, N'La migración 013 solo puede aplicarse a HotelDB.', 1;
IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL
    THROW 51301, N'No existe dbo.VersionEsquema.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 13)
BEGIN
    PRINT N'La versión 013 ya está aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 12)
    THROW 51302, N'Debe aplicar primero la versión 012.', 1;
IF OBJECT_ID(N'res.Reserva', N'U') IS NULL OR OBJECT_ID(N'hab.Habitacion', N'U') IS NULL
    THROW 51303, N'Faltan las tablas de reservaciones o habitaciones.', 1;
IF COL_LENGTH(N'res.Reserva', N'Total') IS NULL OR COL_LENGTH(N'res.Reserva', N'MontoPagado') IS NULL
    THROW 51304, N'Faltan los importes de la reservación.', 1;
IF OBJECT_ID(N'hab.sp_CheckIn', N'P') IS NULL
    THROW 51305, N'Falta el procedimiento de check-in esperado.', 1;
BEGIN TRANSACTION;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
                                   @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51306, N'Otra actualización está en curso.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckIn @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RECEPCION', 'E';

    DECLARE @Estado VARCHAR(12), @Entrada DATE, @Salida DATE,
            @Total DECIMAL(12,2), @Pagado DECIMAL(12,2), @Saldo DECIMAL(12,2),
            @Hoy DATE = CAST(SYSUTCDATETIME() AT TIME ZONE 'UTC'
                             AT TIME ZONE 'Central America Standard Time' AS DATE);
    BEGIN TRY
        BEGIN TRANSACTION;
        -- El bloqueo de esta fila también serializa las actualizaciones del saldo hechas por el trigger de pagos.
        SELECT @Estado = Estado, @Entrada = FechaEntrada, @Salida = FechaSalida,
               @Total = Total, @Pagado = MontoPagado
        FROM res.Reserva WITH (UPDLOCK, HOLDLOCK)
        WHERE IdReserva = @IdReserva;

        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @Estado <> 'CONFIRMADA'
            THROW 50040, N'Solo se hace check-in de reservaciones confirmadas.', 1;
        SET @Saldo = @Total - @Pagado;
        IF @Saldo > 0
        BEGIN
            DECLARE @Mensaje NVARCHAR(2048) = CONCAT(
                N'No es posible realizar el check-in. La reservación tiene un saldo pendiente de ₡',
                FORMAT(@Saldo, N'N2', N'es-CR'), N'.');
            THROW 50043, @Mensaje, 1;
        END;
        IF @Hoy < @Entrada OR @Hoy >= @Salida
            THROW 50041, N'El check-in solo puede hacerse dentro de las fechas reservadas.', 1;
        IF EXISTS (
            SELECT 1 FROM res.ReservaHabitacion lin
            JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
            WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA'
              AND lin.FechaDesde <= @Hoy AND h.Estado <> 'DISPONIBLE')
            THROW 50042, N'Alguna habitación asignada no está lista. Asigne otra con el cambio de habitación.', 1;

        UPDATE res.Reserva SET Estado = 'CHECKIN', FechaModificacion = SYSDATETIME()
        WHERE IdReserva = @IdReserva;
        UPDATE h SET Estado = 'OCUPADA'
        FROM hab.Habitacion h
        JOIN res.ReservaHabitacion lin ON lin.IdHabitacion = h.IdHabitacion
        WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA' AND lin.FechaDesde <= @Hoy;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;

    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos + lin.Ninos AS Personas
    FROM res.ReservaHabitacion lin
    JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
    WHERE lin.IdReserva = @IdReserva AND lin.Estado = 'ACTIVA';
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
INSERT dbo.VersionEsquema(Version, Nombre)
VALUES (13, N'Check-in con pago completo y fecha operativa de Costa Rica');
COMMIT TRANSACTION;
PRINT N'013 aplicada.';
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/014_Cancelaciones_Devoluciones.sql
-- =====================================================================
/* 014: política versionada, aceptación y devolución separada de la cancelación.
   Preparada para HotelDB con 013. Ejecutar con sqlcmd -b -I -f 65001 en una conexión.
   Las reservas existentes conservan NULL = versión 1 (catálogo legado congelado).
   No se actualizan registros de reservas, pagos, cancelaciones ni credenciales existentes.
   PROCESADA significa registro financiero interno, nunca transferencia bancaria. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO
IF DB_NAME() <> N'HotelDB' THROW 51400, N'Base no reconocida.', 1;
IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL THROW 51401, N'Falta el historial de versiones.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 14)
BEGIN
    PRINT N'014 ya aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 13)
    THROW 51402, N'Aplique primero 013.', 1;
BEGIN TRANSACTION;
DECLARE @bloqueo INT;
EXEC @bloqueo = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones', @LockMode = 'Exclusive',
    @LockOwner = 'Transaction', @LockTimeout = 10000;
IF @bloqueo < 0 THROW 51403, N'Otra actualización está en curso.', 1;
SELECT (SELECT COUNT_BIG(*) FROM res.Reserva) Reservas, (SELECT COUNT_BIG(*) FROM res.Pago) Pagos,
       (SELECT COUNT_BIG(*) FROM res.Cancelacion) Cancelaciones, (SELECT COUNT_BIG(*) FROM hab.Habitacion) Habitaciones
INTO #Control014;

-- Expansión compatible: los clientes antiguos conservan política 1 mientras V2 no se active.
-- La API no puede activar/desactivar esta transición. La activación es manual y posterior a publicar/verificar ambos componentes.
CREATE TABLE res.ActivacionPoliticaCancelacion(
 Id TINYINT NOT NULL CONSTRAINT PK_ActivacionPolitica PRIMARY KEY CONSTRAINT CK_ActivacionPolitica_Unica CHECK(Id=1),
 Activa BIT NOT NULL CONSTRAINT DF_ActivacionPolitica_Activa DEFAULT 0,
 FechaPreparacionUtc DATETIME2(0) NOT NULL CONSTRAINT DF_ActivacionPolitica_Preparada DEFAULT SYSUTCDATETIME(),
 FechaActivacionUtc DATETIME2(0) NULL,ShaBackend CHAR(40) NULL,ShaFrontend CHAR(40) NULL,EjecutadaPor SYSNAME NULL,
 CONSTRAINT CK_ActivacionPolitica_Evidencia CHECK((Activa=0 AND FechaActivacionUtc IS NULL AND ShaBackend IS NULL AND ShaFrontend IS NULL AND EjecutadaPor IS NULL)
 OR(Activa=1 AND FechaActivacionUtc IS NOT NULL AND ShaBackend IS NOT NULL AND ShaFrontend IS NOT NULL AND EjecutadaPor IS NOT NULL)));
INSERT res.ActivacionPoliticaCancelacion(Id,Activa) VALUES(1,0);

CREATE TABLE res.VersionPoliticaCancelacion(
    Version INT NOT NULL CONSTRAINT PK_VersionPoliticaCancelacion PRIMARY KEY,
    Codigo VARCHAR(40) NOT NULL CONSTRAINT UQ_VersionPoliticaCancelacion UNIQUE,
    Descripcion NVARCHAR(2000) NOT NULL,
    DescuentoFrecuente DECIMAL(5,2) NOT NULL,
    FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
INSERT res.VersionPoliticaCancelacion(Version, Codigo, Descripcion, DescuentoFrecuente)
VALUES (1, 'LEGADO_012', N'Condiciones anteriores, conservadas para reservaciones existentes.',
        CAST(dbo.fn_Param('PCT_DESC_PENALIZACION_FRECUENTE') AS DECIMAL(5,2))),
       (2, 'PROGRESIVA_2026', N'Primera hora inclusive: 0 %. Después: hasta 48 horas del ingreso, 100 %; más de 48 horas y menos de 8 días, 90 %; de 8 a menos de 15 días, 60 %; de 15 a 30 días inclusive, 40 %. A más de 30 días: hasta 24 horas inclusive desde la creación, 5 %; después, 10 %. Porcentaje sobre dinero recibido menos devoluciones anteriores. La cancelación no genera deuda adicional. No se aplica después del check-in.', 0);
CREATE TABLE res.TramoPoliticaLegado(
    IdPolitica INT NOT NULL CONSTRAINT PK_TramoPoliticaLegado PRIMARY KEY,
    Nombre VARCHAR(80) NOT NULL, HorasMinimas INT NOT NULL,
    PorcentajePenalizacion DECIMAL(5,2) NOT NULL
);
INSERT res.TramoPoliticaLegado SELECT IdPolitica, Nombre, HorasMinimas, PorcentajePenalizacion
FROM res.PoliticaCancelacion WHERE Activa = 1;
IF NOT EXISTS (SELECT 1 FROM res.TramoPoliticaLegado WHERE HorasMinimas = 0)
    THROW 51404, N'La política histórica no cubre la cancelación inmediata.', 1;
ALTER TABLE res.Reserva ADD VersionPoliticaCancelacion INT NULL,
    FechaCreacionPoliticaUtc DATETIME2(0) NULL, FechaCheckInPoliticaUtc DATETIME2(0) NULL;
ALTER TABLE res.Reserva ADD CONSTRAINT FK_Reserva_VersionPolitica FOREIGN KEY(VersionPoliticaCancelacion)
    REFERENCES res.VersionPoliticaCancelacion(Version);
CREATE TABLE res.AceptacionPoliticaCancelacion(
    IdReserva INT NOT NULL CONSTRAINT PK_AceptacionPoliticaCancelacion PRIMARY KEY
        CONSTRAINT FK_Aceptacion_Reserva REFERENCES res.Reserva(IdReserva),
    Version INT NOT NULL CONSTRAINT FK_Aceptacion_Version REFERENCES res.VersionPoliticaCancelacion(Version),
    IdCliente INT NOT NULL CONSTRAINT FK_Aceptacion_Cliente REFERENCES res.Cliente(IdCliente),
    IdUsuario INT NOT NULL CONSTRAINT FK_Aceptacion_Usuario REFERENCES seg.Usuario(IdUsuario),
    Canal VARCHAR(10) NOT NULL, Evidencia VARCHAR(120) NOT NULL,
    FechaUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
CREATE TABLE res.DevolucionCancelacion(
    IdDevolucion INT IDENTITY(1,1) CONSTRAINT PK_DevolucionCancelacion PRIMARY KEY,
    IdCancelacion INT NOT NULL CONSTRAINT UQ_DevolucionCancelacion UNIQUE
        CONSTRAINT FK_Devolucion_Cancelacion REFERENCES res.Cancelacion(IdCancelacion),
    MaximoReembolsable DECIMAL(12,2) NOT NULL,
    Metodo VARCHAR(15) NOT NULL,
    Estado VARCHAR(12) NOT NULL CONSTRAINT DF_DevolucionEstado DEFAULT 'PENDIENTE',
    MontoProcesado DECIMAL(12,2) NULL,
    IdPago INT NULL CONSTRAINT FK_Devolucion_Pago REFERENCES res.Pago(IdPago),
    IdUsuarioProceso INT NULL CONSTRAINT FK_Devolucion_Usuario REFERENCES seg.Usuario(IdUsuario),
    Motivo VARCHAR(500) NULL, FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    FechaProcesoUtc DATETIME2(0) NULL,
    CONSTRAINT CK_DevolucionMaximo CHECK (MaximoReembolsable > 0),
    CONSTRAINT CK_DevolucionMetodo CHECK (Metodo IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE')),
    CONSTRAINT CK_DevolucionEstado CHECK (Estado IN ('PENDIENTE','PROCESADA','RECHAZADA','FALLIDA')),
    CONSTRAINT CK_DevolucionProceso CHECK (
        (Estado = 'PROCESADA' AND IdPago IS NOT NULL AND MontoProcesado > 0 AND MontoProcesado <= MaximoReembolsable
            AND IdUsuarioProceso IS NOT NULL AND FechaProcesoUtc IS NOT NULL AND Motivo IS NOT NULL)
        OR (Estado <> 'PROCESADA' AND IdPago IS NULL AND MontoProcesado IS NULL))
);
CREATE UNIQUE INDEX UX_DevolucionPago ON res.DevolucionCancelacion(IdPago) WHERE IdPago IS NOT NULL;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_PorcentajeCancelacionV2(@Creada DATETIME2(0), @Cancelada DATETIME2(0), @CheckIn DATETIME2(0))
RETURNS DECIMAL(5,2)
AS
BEGIN
    RETURN CASE WHEN @Cancelada <= DATEADD(HOUR, 1, @Creada) THEN 0
                WHEN @Cancelada >= DATEADD(HOUR, -48, @CheckIn) THEN 100
                WHEN @Cancelada > DATEADD(DAY, -8, @CheckIn) THEN 90
                WHEN @Cancelada > DATEADD(DAY, -15, @CheckIn) THEN 60
                WHEN @Cancelada >= DATEADD(DAY, -30, @CheckIn) THEN 40
                WHEN @Cancelada <= DATEADD(HOUR, 24, @Creada) THEN 5
                ELSE 10 END;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_CalculoCancelacion(@IdReserva INT, @Fecha DATETIME2(0))
RETURNS TABLE
AS RETURN
WITH b AS (
    SELECT r.*, c.EsFrecuente, COALESCE(r.VersionPoliticaCancelacion, 1) AS VersionPolitica,
           COALESCE(r.FechaCheckInPoliticaUtc,
               DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT), CAST(r.FechaEntrada AS DATETIME2(0)))) AS CheckInPolitica,
           -- SUM devuelve DECIMAL(38,2). Acotar antes de restar evita que SQL reduzca la escala y pierda centavos.
           CAST(ISNULL(p.Recibido, 0) AS DECIMAL(18,2)) AS TotalRecibido,
           CAST(ISNULL(p.Devuelto, 0) AS DECIMAL(18,2)) AS DevolucionesAnteriores
    FROM res.Reserva r JOIN res.Cliente c ON c.IdCliente = r.IdCliente
    OUTER APPLY (SELECT SUM(CASE WHEN TipoMovimiento <> 'REEMBOLSO' THEN Monto ELSE 0 END) Recibido,
                        SUM(CASE WHEN TipoMovimiento = 'REEMBOLSO' THEN Monto ELSE 0 END) Devuelto
                 FROM res.Pago WHERE IdReserva = r.IdReserva AND Anulado = 0) p
    WHERE r.IdReserva = @IdReserva
), k AS (
    SELECT b.*, pol.IdPolitica,
           CASE WHEN VersionPolitica = 1 THEN pol.Nombre ELSE v.Descripcion END AS Politica,
           CAST(CASE WHEN VersionPolitica = 1 THEN pol.PorcentajePenalizacion
                ELSE res.fn_PorcentajeCancelacionV2(FechaCreacionPoliticaUtc, @Fecha, CheckInPolitica) END AS DECIMAL(5,2)) AS PorcentajePenalizacion,
           v.DescuentoFrecuente
    FROM b JOIN res.VersionPoliticaCancelacion v ON v.Version = b.VersionPolitica
    OUTER APPLY (SELECT TOP (1) * FROM res.TramoPoliticaLegado
                 WHERE HorasMinimas <= CASE WHEN @Fecha > CheckInPolitica THEN 0 ELSE DATEDIFF(HOUR, @Fecha, CheckInPolitica) END
                 ORDER BY HorasMinimas DESC) pol
), m AS (
    SELECT k.*, CAST(PorcentajePenalizacion * CASE WHEN VersionPolitica = 1 AND EsFrecuente = 1
              THEN (100 - DescuentoFrecuente) / 100 ELSE 1 END AS DECIMAL(5,2)) AS PorcentajeAplicado
    FROM k
)
SELECT IdReserva, DATEDIFF(HOUR, @Fecha, CheckInPolitica) AS HorasAntelacion,
       CASE WHEN VersionPolitica = 1 THEN IdPolitica END AS IdPolitica, Politica, PorcentajePenalizacion,
       EsFrecuente, PorcentajeAplicado, CAST(TotalRecibido - DevolucionesAnteriores AS DECIMAL(12,2)) AS MontoPagado,
       CAST(ROUND((TotalRecibido - DevolucionesAnteriores) * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2)) AS MontoRetenido,
       CAST((TotalRecibido - DevolucionesAnteriores) - ROUND((TotalRecibido - DevolucionesAnteriores) * PorcentajeAplicado / 100, 2) AS DECIMAL(12,2)) AS MontoReembolso,
       VersionPolitica, Total AS TotalReserva, TotalRecibido, DevolucionesAnteriores
FROM m;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_PoliticaCancelacionActual
AS
BEGIN
    SET NOCOUNT ON;
    SELECT Version, Codigo, Descripcion, CONVERT(BIT,(SELECT Activa FROM res.ActivacionPoliticaCancelacion WHERE Id=1)) AceptacionObligatoria
    FROM res.VersionPoliticaCancelacion WHERE Version = 2;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_SimularCancelacion @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva) THROW 50030, N'La reservación no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','CONFIRMADA'))
        THROW 50032, N'Solo se calcula la cancelación de una reserva pendiente o confirmada, antes del check-in.', 1;
    DECLARE @Ahora DATETIME2(0) = CASE WHEN EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
        THEN SYSUTCDATETIME() ELSE SYSDATETIME() END;
    SELECT *, MontoReembolso AS MaximoReembolsable FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ConsultarDevolucionCancelacion @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT d.IdDevolucion, d.Estado, d.MaximoReembolsable, d.MontoProcesado, d.Metodo,
           d.Motivo, d.FechaRegistroUtc, d.FechaProcesoUtc, CAST('REGISTRO_INTERNO' AS VARCHAR(20)) AS Naturaleza
    FROM res.Cancelacion c JOIN res.DevolucionCancelacion d ON d.IdCancelacion = c.IdCancelacion
    WHERE c.IdReserva = @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CondicionesPoliticaReserva @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT v.Version, v.Codigo, v.Descripcion, a.FechaUtc AS FechaAceptacionUtc, a.Evidencia, a.IdUsuario
    FROM res.Reserva r JOIN res.VersionPoliticaCancelacion v ON v.Version = COALESCE(r.VersionPoliticaCancelacion, 1)
    LEFT JOIN res.AceptacionPoliticaCancelacion a ON a.IdReserva = r.IdReserva
    WHERE r.IdReserva = @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ProcesarDevolucionCancelacion
    @IdReserva INT, @IdUsuario INT, @Motivo VARCHAR(500), @Monto DECIMAL(12,2) = NULL,
    @Estado VARCHAR(12) = 'PROCESADA'
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @Estado NOT IN ('PROCESADA','FALLIDA','RECHAZADA') THROW 50300, N'Estado de devolución inválido.', 1;
    IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50301, N'Indique el motivo y la evidencia del registro interno.', 1;
    DECLARE @Id INT, @Actual VARCHAR(12), @Maximo DECIMAL(12,2), @Pagado DECIMAL(12,2), @Metodo VARCHAR(15), @IdPago INT;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Pagado = MontoPagado FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Pagado IS NULL THROW 50030, N'La reservación no existe.', 1;
        SELECT @Id = d.IdDevolucion, @Actual = d.Estado, @Maximo = d.MaximoReembolsable, @Metodo = d.Metodo
        FROM res.DevolucionCancelacion d WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Cancelacion c ON c.IdCancelacion = d.IdCancelacion WHERE c.IdReserva = @IdReserva;
        IF @Id IS NULL THROW 50302, N'No existe saldo disponible para devolución por cancelación.', 1;
        IF @Actual IN ('PROCESADA','RECHAZADA') THROW 50303, N'La devolución ya está finalizada: no se procesa nuevamente.', 1;
        IF @Estado = 'PROCESADA'
        BEGIN
            SET @Monto = COALESCE(@Monto, @Maximo);
            IF @Monto <= 0 THROW 50304, N'El monto de devolución debe ser mayor que cero.', 1;
            IF @Monto > @Maximo OR @Monto > @Pagado
            BEGIN
                DECLARE @Mensaje NVARCHAR(2048) = CONCAT(N'El monto solicitado supera el máximo reembolsable de ₡',
                    FORMAT(IIF(@Maximo < @Pagado, @Maximo, @Pagado), 'N2', 'es-CR'), N'.');
                THROW 50305, @Mensaje, 1;
            END;
            IF @Monto < @Maximo AND adm.fn_EsJefe(@IdUsuario) = 0
                THROW 50306, N'Solo el Jefe General puede reducir la devolución, con justificación.', 1;
            INSERT res.Pago(IdReserva, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
            VALUES (@IdReserva, 'REEMBOLSO', @Metodo, @Monto, CONCAT('DEV-CANCEL-', @Id), @IdUsuario);
            SET @IdPago = SCOPE_IDENTITY();
        END;
        IF @Estado = 'RECHAZADA' AND adm.fn_EsJefe(@IdUsuario) = 0
            THROW 50306, N'Solo el Jefe General puede rechazar una devolución con justificación.', 1;
        UPDATE res.DevolucionCancelacion SET Estado = @Estado,
            MontoProcesado = CASE WHEN @Estado = 'PROCESADA' THEN @Monto END, IdPago = @IdPago,
            IdUsuarioProceso = @IdUsuario, Motivo = LTRIM(RTRIM(@Motivo)), FechaProcesoUtc = SYSUTCDATETIME()
        WHERE IdDevolucion = @Id;
        INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosNuevos, IdUsuario)
        VALUES ('res.DevolucionCancelacion', 'UPDATE', @Id,
            (SELECT @IdReserva AS IdReserva, @Estado AS Estado, @Monto AS Monto, @Maximo AS Maximo,
                    @Motivo AS Motivo, 'REGISTRO_INTERNO' AS Naturaleza FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), @IdUsuario);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION; THROW; END CATCH;
    EXEC res.sp_ConsultarDevolucionCancelacion @IdReserva;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        SELECT @Activada=Activa FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
        IF @AceptaPolitica=1 AND @VersionPoliticaAceptada=2 SET @VersionNueva=2;
        ELSE IF @Activada=0 AND @VersionPoliticaAceptada IS NULL AND ISNULL(@AceptaPolitica,0)=0 SET @VersionNueva=1;
        ELSE THROW 50310,N'Debe aceptar o comunicar la política de cancelaciones vigente (versión 2).',1;
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        SET @CreacionUtc = SYSUTCDATETIME();
        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor, VersionPoliticaCancelacion, FechaCreacionPoliticaUtc, FechaCheckInPoliticaUtc)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario, @VersionNueva,
                IIF(@VersionNueva=2,@CreacionUtc,NULL),IIF(@VersionNueva=2,@CheckInUtc,NULL));
        SET @IdReserva = SCOPE_IDENTITY();
        IF @VersionNueva=2 INSERT res.AceptacionPoliticaCancelacion(IdReserva, Version, IdCliente, IdUsuario, Canal, Evidencia, FechaUtc)
        VALUES (@IdReserva, 2, @IdCliente, @IdUsuario, @Canal,
            IIF(@Canal = 'RECEPCION', 'EMPLEADO_CONFIRMA_COMUNICACION_VERBAL', 'CLIENTE_ACEPTA_EXPRESAMENTE'), @CreacionUtc);

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', FORMAT(r.Total, 'N2'), N'. Anticipo requerido: ', FORMAT(r.AnticipoRequerido, 'N2'),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT, @VersionPoliticaAceptada = @VersionPoliticaAceptada, @AceptaPolitica = @AceptaPolitica;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA', @IdSolicitudAprobacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200), @PctExc DECIMAL(5,2);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica NVARCHAR(2000), PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @IdSolicitudAprobacion IS NOT NULL AND @IdClienteSolicitante IS NOT NULL THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50301, N'Indique el motivo de la cancelación.', 1;
        IF @MetodoReembolso NOT IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE') THROW 50274, N'Método de devolución inválido.', 1;
        IF EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
            SET @Ahora = SYSUTCDATETIME();
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        -- 012 (inicio)
        IF @IdSolicitudAprobacion IS NOT NULL
        BEGIN
            SELECT @PctExc = CAST(JSON_VALUE(Datos, '$.PorcentajePenalizacion') AS DECIMAL(5,2))
            FROM adm.SolicitudAprobacion
            WHERE IdSolicitud = @IdSolicitudAprobacion AND Tipo = 'CANCELACION_EXCEPCIONAL' AND IdEntidad = @IdReserva
              AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
            IF @PctExc IS NULL THROW 50278, N'La aprobación indicada no corresponde a esta cancelación o ya se usó.', 1;
            UPDATE @Calc SET PorcentajeAplicado = @PctExc,
                             MontoRetenido = ROUND(MontoPagado * @PctExc / 100, 2),
                             MontoReembolso = MontoPagado - ROUND(MontoPagado * @PctExc / 100, 2)
            WHERE @PctExc < PorcentajeAplicado;
        END
        -- 012 (fin)

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.DevolucionCancelacion(IdCancelacion, MaximoReembolsable, Metodo)
        SELECT c.IdCancelacion, k.MontoReembolso, @MetodoReembolso
        FROM res.Cancelacion c CROSS JOIN @Calc k
        WHERE c.IdReserva = @IdReserva AND k.MontoReembolso > 0;
        INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosNuevos, IdUsuario)
        SELECT 'res.DevolucionCancelacion', 'INSERT', d.IdDevolucion,
            (SELECT @IdReserva AS IdReserva, d.MaximoReembolsable, d.Estado, 'REGISTRO_INTERNO' AS Naturaleza
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), @IdUsuario
        FROM res.DevolucionCancelacion d JOIN res.Cancelacion c ON c.IdCancelacion = d.IdCancelacion
        WHERE c.IdReserva = @IdReserva;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', FORMAT(k.MontoPagado, 'N2'), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      FORMAT(k.MontoRetenido, 'N2'), N'). Devolución pendiente de registro interno: ', FORMAT(k.MontoReembolso, 'N2'), N'.',
                      IIF(k.EsFrecuente = 1 AND COALESCE(r.VersionPoliticaCancelacion, 1) = 1,
                          N' Se aplicó el beneficio de cliente frecuente de la política histórica.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT k.*, COALESCE(r.VersionPoliticaCancelacion, 1) AS VersionPolitica, r.Total AS TotalReserva,
           p.TotalRecibido, p.DevolucionesAnteriores, k.MontoReembolso AS MaximoReembolsable,
           CASE WHEN k.MontoReembolso > 0 THEN 'PENDIENTE' ELSE 'SIN_DEVOLUCION' END AS EstadoDevolucion
    FROM @Calc k CROSS JOIN res.Reserva r
    OUTER APPLY (SELECT SUM(CASE WHEN TipoMovimiento <> 'REEMBOLSO' THEN Monto ELSE 0 END) AS TotalRecibido,
                        SUM(CASE WHEN TipoMovimiento = 'REEMBOLSO' THEN Monto ELSE 0 END) AS DevolucionesAnteriores
                 FROM res.Pago WHERE IdReserva = @IdReserva AND Anulado = 0) p
    WHERE r.IdReserva = @IdReserva;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_RegistrarPago
    @IdReserva INT, @TipoMovimiento VARCHAR(12), @Metodo VARCHAR(15), @Monto DECIMAL(12,2),
    @Referencia VARCHAR(50) = NULL, @IdUsuario INT = NULL, @IdFactura INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @TipoMovimiento = 'REEMBOLSO' EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF @TipoMovimiento = 'REEMBOLSO' AND EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'Utilice el procesamiento de devolución de la cancelación: no se permite un reembolso paralelo.', 1;
    -- 012 (inicio)
    IF @TipoMovimiento = 'REEMBOLSO' AND adm.fn_EsJefe(@IdUsuario) = 0 AND EXISTS (
           SELECT 1 FROM res.Reserva r
           WHERE r.IdReserva = @IdReserva AND r.Estado <> 'EXPIRADA'
             AND (r.Estado IN ('CANCELADA','NO_SHOW') OR @Monto > IIF(r.MontoPagado > r.Total, r.MontoPagado - r.Total, 0)))
        THROW 50277, N'Esta devolución supera el saldo a favor del cliente: solicítela como devolución excepcional para que la apruebe el Jefe General.', 1;
    -- 012 (fin)
    BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @ReservaBloqueada INT;
    SELECT @ReservaBloqueada = IdReserva FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
    IF @ReservaBloqueada IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @TipoMovimiento = 'REEMBOLSO' AND EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'Utilice el procesamiento de devolución de la cancelación: no se permite un reembolso paralelo.', 1;
    INSERT res.Pago(IdReserva, IdFactura, TipoMovimiento, Metodo, Monto, Referencia, RegistradoPor)
    VALUES (@IdReserva, @IdFactura, @TipoMovimiento, @Metodo, @Monto, @Referencia, @IdUsuario);
    COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT IdReserva, CodigoReserva, Estado, Total, AnticipoRequerido, MontoPagado, SaldoAnticipo, SaldoTotal
    FROM res.Reserva WHERE IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, MontoPagado, SaldoPendiente, FechaLimite, Estado
    FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_SolicitarDevolucionExcepcional
    @IdReserva INT, @Monto DECIMAL(12,2), @Metodo VARCHAR(15), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'La devolución de una cancelación se procesa por su saldo pendiente; no se aumenta por excepción.', 1;
    IF @Metodo NOT IN ('SINPE','TRANSFERENCIA','TARJETA','EFECTIVO') THROW 50274, N'Método de devolución inválido.', 1;
    IF @Monto IS NULL OR @Monto <= 0 THROW 50276, N'El monto de la devolución debe ser mayor a cero.', 1;
    SELECT @Codigo = CodigoReserva, @Pagado = MontoPagado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Codigo IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Monto > @Pagado THROW 50276, N'El monto de la devolución supera lo pagado por el cliente.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Monto AS Monto, @Metodo AS Metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_SolicitarCancelacionExcepcional
    @IdReserva INT, @PorcentajePenalizacion DECIMAL(5,2), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @PctPolitica DECIMAL(5,2), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @PorcentajePenalizacion IS NULL OR @PorcentajePenalizacion < 0 OR @PorcentajePenalizacion > 100
        THROW 50273, N'El porcentaje de penalización debe estar entre 0 y 100.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;
    DECLARE @FechaCalculo DATETIME2(0) = CASE WHEN EXISTS (
        SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
        THEN SYSUTCDATETIME() ELSE SYSDATETIME() END;
    SELECT @PctPolitica = PorcentajeAplicado, @Pagado = MontoPagado FROM res.fn_CalculoCancelacion(@IdReserva, @FechaCalculo);
    IF @PorcentajePenalizacion >= @PctPolitica
    BEGIN
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' % de penalización: la excepción debe ser menor. ',
                          N'Para cancelar según la política use la cancelación normal.');
        THROW 50275, @msg, 1;
    END
    SET @Datos = (SELECT @IdReserva AS IdReserva, @PorcentajePenalizacion AS PorcentajePenalizacion,
                         @PctPolitica AS PorcentajePolitica, @Pagado AS MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Cancelar ', @Codigo, ' con ', FORMAT(@PorcentajePenalizacion, '0.##'), ' % de penalización (la política aplica ',
                          FORMAT(@PctPolitica, '0.##'), ' %)');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CANCELACION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO

CREATE OR ALTER TRIGGER res.trg_Pago_DevolucionCancelacion ON res.Pago AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (
        SELECT 1 FROM inserted i JOIN res.Cancelacion c ON c.IdReserva = i.IdReserva
        LEFT JOIN res.DevolucionCancelacion d ON d.IdCancelacion = c.IdCancelacion
        WHERE i.TipoMovimiento = 'REEMBOLSO' AND (d.IdDevolucion IS NULL OR d.Estado NOT IN ('PENDIENTE','FALLIDA')
              OR i.Referencia IS NULL OR i.Referencia <> CONCAT('DEV-CANCEL-', d.IdDevolucion)
              OR i.Monto > d.MaximoReembolsable))
        THROW 50309, N'El reembolso no corresponde a una devolución pendiente de cancelación.', 1;
END;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_VersionPolitica_Inmutable ON res.VersionPoliticaCancelacion INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'Las versiones de política no se editan: se registra una nueva versión.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_TramoPoliticaLegado_Inmutable ON res.TramoPoliticaLegado INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'Las condiciones históricas de cancelación son inmutables.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_AceptacionPolitica_Inmutable ON res.AceptacionPoliticaCancelacion INSTEAD OF UPDATE, DELETE
AS
    THROW 50311, N'La evidencia de aceptación de política es inmutable.', 1;
GO
IF @@TRANCOUNT = 0 SET NOEXEC ON;
GO
IF EXISTS (SELECT 1 FROM #Control014 WHERE Reservas <> (SELECT COUNT_BIG(*) FROM res.Reserva)
    OR Pagos <> (SELECT COUNT_BIG(*) FROM res.Pago) OR Cancelaciones <> (SELECT COUNT_BIG(*) FROM res.Cancelacion)
    OR Habitaciones <> (SELECT COUNT_BIG(*) FROM hab.Habitacion))
    THROW 51405, N'Cambió un conteo de datos que debía conservarse.', 1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_ActivacionPolitica_Definitiva ON res.ActivacionPoliticaCancelacion AFTER UPDATE,DELETE AS
BEGIN
 IF NOT EXISTS(SELECT 1 FROM inserted) OR EXISTS(SELECT 1 FROM deleted WHERE Activa=1)
  THROW 50312,N'La activación de la política es definitiva y su evidencia es inmutable.',1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Reserva_PoliticaActiva ON res.Reserva AFTER INSERT AS
BEGIN
 IF EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WITH(HOLDLOCK) WHERE Id=1 AND Activa=1)
 AND EXISTS(SELECT 1 FROM inserted WHERE ISNULL(VersionPoliticaCancelacion,1)<>2)
  THROW 50310,N'Las nuevas reservaciones requieren aceptación de la política versión 2.',1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_ActivarPoliticaCancelacion
 @ShaBackend VARCHAR(40),@ShaFrontend VARCHAR(40),@ConfirmoPublicacionVerificada BIT=0 AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 IF ISNULL(IS_MEMBER('db_owner'),0)<>1 AND USER_NAME()<>'dbo' THROW 50311,N'La activación requiere administración de la base.',1;
 IF ISNULL(@ConfirmoPublicacionVerificada,0)<>1 OR LEN(ISNULL(@ShaBackend,''))<>40 OR LEN(ISNULL(@ShaFrontend,''))<>40
 OR @ShaBackend COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-fA-F]%' OR @ShaFrontend COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9a-fA-F]%'
 OR @ShaBackend=REPLICATE('0',40) OR @ShaFrontend=REPLICATE('0',40)
  THROW 50311,N'Confirme la publicación verificada y sus SHA completos antes de activar.',1;
 IF (SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version BETWEEN 13 AND 18)<>6 THROW 50311,N'Complete y verifique primero el esquema 013–018.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  IF EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1 AND Activa=1)
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM res.ActivacionPoliticaCancelacion WHERE Id=1 AND ShaBackend=@ShaBackend AND ShaFrontend=@ShaFrontend)
    THROW 50312,N'La política ya se activó con otra evidencia de publicación.',1;
   COMMIT; RETURN;
  END;
  UPDATE res.ActivacionPoliticaCancelacion SET Activa=1,FechaActivacionUtc=SYSUTCDATETIME(),ShaBackend=@ShaBackend,ShaFrontend=@ShaFrontend,EjecutadaPor=ORIGINAL_LOGIN() WHERE Id=1;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
 DENY INSERT,UPDATE,DELETE ON res.ActivacionPoliticaCancelacion TO rol_api;
 DENY EXECUTE ON res.sp_ActivarPoliticaCancelacion TO rol_api;
END;
INSERT dbo.VersionEsquema(Version, Nombre) VALUES (14, N'Política versionada, aceptación y devoluciones pendientes');
COMMIT TRANSACTION;
PRINT N'014 aplicada.';
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/015_Facturacion_Datos_Fiscales.sql
-- =====================================================================
/* 015 — Perfiles fiscales versionados y factura normal/electrónica simulada.
   PREPARADA LOCALMENTE. No aplicar en Azure hasta coordinar la publicación.
   Requiere 014; sqlcmd -b -I -f 65001, una sola conexión y recuperación verificada.
   No cambia registros originales. El catálogo público se incluye sin dependencias de red. */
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
IF DB_NAME() <> N'HotelDB' THROW 51500, N'Base no reconocida.', 1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51501, N'Falta el historial de versiones.', 1;
IF EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version=15)
BEGIN
    PRINT N'015 ya aplicada.';
    SET NOEXEC ON;
END;
GO
IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version=14) THROW 51502, N'Aplique primero 014.', 1;
BEGIN TRANSACTION;
DECLARE @Bloqueo INT;
EXEC @Bloqueo=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones', @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=10000;
IF @Bloqueo<0 THROW 51503, N'Otra actualización está en curso.', 1;
SELECT (SELECT COUNT_BIG(*) FROM fac.Factura) Facturas, (SELECT COUNT_BIG(*) FROM res.Reserva) Reservas,
       (SELECT COUNT_BIG(*) FROM res.Pago) Pagos, (SELECT COUNT_BIG(*) FROM hab.Habitacion) Habitaciones INTO #Control015;
CREATE TABLE fac.ProvinciaFiscal(Codigo CHAR(1) NOT NULL CONSTRAINT PK_ProvinciaFiscal PRIMARY KEY, Nombre NVARCHAR(80) NOT NULL);
CREATE TABLE fac.CantonFiscal(Codigo CHAR(3) NOT NULL CONSTRAINT PK_CantonFiscal PRIMARY KEY, Provincia CHAR(1) NOT NULL
    CONSTRAINT FK_CantonFiscal_Provincia REFERENCES fac.ProvinciaFiscal(Codigo), Nombre NVARCHAR(80) NOT NULL,
    CONSTRAINT CK_CantonFiscal_Codigo CHECK(LEFT(Codigo,1)=Provincia));
CREATE TABLE fac.DistritoFiscal(Codigo CHAR(5) NOT NULL CONSTRAINT PK_DistritoFiscal PRIMARY KEY, Canton CHAR(3) NOT NULL
    CONSTRAINT FK_DistritoFiscal_Canton REFERENCES fac.CantonFiscal(Codigo), Nombre NVARCHAR(80) NOT NULL,
    CONSTRAINT CK_DistritoFiscal_Codigo CHECK(LEFT(Codigo,3)=Canton));
INSERT fac.ProvinciaFiscal(Codigo,Nombre) VALUES
(N'1',N'San José'),
(N'2',N'Alajuela'),
(N'3',N'Cartago'),
(N'4',N'Heredia'),
(N'5',N'Guanacaste'),
(N'6',N'Puntarenas'),
(N'7',N'Limón');
INSERT fac.CantonFiscal(Codigo,Provincia,Nombre) VALUES
(N'101',N'1',N'San José'),
(N'102',N'1',N'Escazú'),
(N'103',N'1',N'Desamparados'),
(N'104',N'1',N'Puriscal'),
(N'105',N'1',N'Tarrazú'),
(N'106',N'1',N'Aserrí'),
(N'107',N'1',N'Mora'),
(N'108',N'1',N'Goicoechea'),
(N'109',N'1',N'Santa Ana'),
(N'110',N'1',N'Alajuelita'),
(N'111',N'1',N'Vázquez de Coronado'),
(N'112',N'1',N'Acosta'),
(N'113',N'1',N'Tibás'),
(N'114',N'1',N'Moravia'),
(N'115',N'1',N'Montes de Oca'),
(N'116',N'1',N'Turrubares'),
(N'117',N'1',N'Dota'),
(N'118',N'1',N'Curridabat'),
(N'119',N'1',N'Pérez Zeledón'),
(N'120',N'1',N'León Cortés Castro'),
(N'201',N'2',N'Alajuela'),
(N'202',N'2',N'San Ramón'),
(N'203',N'2',N'Grecia'),
(N'204',N'2',N'San Mateo'),
(N'205',N'2',N'Atenas'),
(N'206',N'2',N'Naranjo'),
(N'207',N'2',N'Palmares'),
(N'208',N'2',N'Poás'),
(N'209',N'2',N'Orotina'),
(N'210',N'2',N'San Carlos'),
(N'211',N'2',N'Zarcero'),
(N'212',N'2',N'Sarchí'),
(N'213',N'2',N'Upala'),
(N'214',N'2',N'Los Chiles'),
(N'215',N'2',N'Guatuso'),
(N'216',N'2',N'Río Cuarto'),
(N'301',N'3',N'Cartago'),
(N'302',N'3',N'Paraíso'),
(N'303',N'3',N'La Unión'),
(N'304',N'3',N'Jiménez'),
(N'305',N'3',N'Turrialba'),
(N'306',N'3',N'Alvarado'),
(N'307',N'3',N'Oreamuno'),
(N'308',N'3',N'El Guarco'),
(N'401',N'4',N'Heredia'),
(N'402',N'4',N'Barva'),
(N'403',N'4',N'Santo Domingo'),
(N'404',N'4',N'Santa Bárbara'),
(N'405',N'4',N'San Rafael'),
(N'406',N'4',N'San Isidro'),
(N'407',N'4',N'Belén'),
(N'408',N'4',N'Flores'),
(N'409',N'4',N'San Pablo'),
(N'410',N'4',N'Sarapiquí'),
(N'501',N'5',N'Liberia'),
(N'502',N'5',N'Nicoya'),
(N'503',N'5',N'Santa Cruz'),
(N'504',N'5',N'Bagaces'),
(N'505',N'5',N'Carrillo'),
(N'506',N'5',N'Cañas'),
(N'507',N'5',N'Abangares'),
(N'508',N'5',N'Tilarán'),
(N'509',N'5',N'Nandayure'),
(N'510',N'5',N'La Cruz'),
(N'511',N'5',N'Hojancha'),
(N'601',N'6',N'Puntarenas'),
(N'602',N'6',N'Esparza'),
(N'603',N'6',N'Buenos Aires'),
(N'604',N'6',N'Montes de Oro'),
(N'605',N'6',N'Osa'),
(N'606',N'6',N'Quepos'),
(N'607',N'6',N'Golfito'),
(N'608',N'6',N'Coto Brus'),
(N'609',N'6',N'Parrita'),
(N'610',N'6',N'Corredores'),
(N'611',N'6',N'Garabito'),
(N'612',N'6',N'Monteverde'),
(N'613',N'6',N'Puerto Jiménez'),
(N'701',N'7',N'Limón'),
(N'702',N'7',N'Pococí'),
(N'703',N'7',N'Siquirres'),
(N'704',N'7',N'Talamanca'),
(N'705',N'7',N'Matina'),
(N'706',N'7',N'Guácimo');
INSERT fac.DistritoFiscal(Codigo,Canton,Nombre) VALUES
(N'10101',N'101',N'Carmen'),
(N'10102',N'101',N'Merced'),
(N'10103',N'101',N'Hospital'),
(N'10104',N'101',N'Catedral'),
(N'10105',N'101',N'Zapote'),
(N'10106',N'101',N'San Francisco de Dos Ríos'),
(N'10107',N'101',N'Uruca'),
(N'10108',N'101',N'Mata Redonda'),
(N'10109',N'101',N'Pavas'),
(N'10110',N'101',N'Hatillo'),
(N'10111',N'101',N'San Sebastián'),
(N'10201',N'102',N'Escazú'),
(N'10202',N'102',N'San Antonio'),
(N'10203',N'102',N'San Rafael'),
(N'10301',N'103',N'Desamparados'),
(N'10302',N'103',N'San Miguel'),
(N'10303',N'103',N'San Juan de Dios'),
(N'10304',N'103',N'San Rafael Arriba'),
(N'10305',N'103',N'San Antonio'),
(N'10306',N'103',N'Frailes'),
(N'10307',N'103',N'Patarrá'),
(N'10308',N'103',N'San Cristobal'),
(N'10309',N'103',N'Rosario'),
(N'10310',N'103',N'Damas'),
(N'10311',N'103',N'San Rafael Abajo'),
(N'10312',N'103',N'Gravilias'),
(N'10313',N'103',N'Los Guido'),
(N'10401',N'104',N'Santiago'),
(N'10402',N'104',N'Mercedes Sur'),
(N'10403',N'104',N'Barbacoas'),
(N'10404',N'104',N'Grifo Alto'),
(N'10405',N'104',N'San Rafael'),
(N'10406',N'104',N'Candelarita'),
(N'10407',N'104',N'Desamparaditos'),
(N'10408',N'104',N'San Antonio'),
(N'10409',N'104',N'Chires'),
(N'10501',N'105',N'San Marcos'),
(N'10502',N'105',N'San Lorenzo'),
(N'10503',N'105',N'San Carlos'),
(N'10601',N'106',N'Aserrí'),
(N'10602',N'106',N'Tarbaca'),
(N'10603',N'106',N'Vuelta de Jorco'),
(N'10604',N'106',N'San Gabriel'),
(N'10605',N'106',N'Legua'),
(N'10606',N'106',N'Monterrey'),
(N'10607',N'106',N'Salitrillos'),
(N'10701',N'107',N'Colón'),
(N'10702',N'107',N'Guayabo'),
(N'10703',N'107',N'Tabarcia'),
(N'10704',N'107',N'Piedras Negras'),
(N'10705',N'107',N'Picagres'),
(N'10706',N'107',N'Jaris'),
(N'10707',N'107',N'Quitirrisí'),
(N'10801',N'108',N'Guadalupe'),
(N'10802',N'108',N'San Francisco'),
(N'10803',N'108',N'Calle Blancos'),
(N'10804',N'108',N'Mata de Plátano'),
(N'10805',N'108',N'Ipís'),
(N'10806',N'108',N'Rancho Redondo'),
(N'10807',N'108',N'Purral'),
(N'10901',N'109',N'Santa Ana'),
(N'10902',N'109',N'Salitral'),
(N'10903',N'109',N'Pozos'),
(N'10904',N'109',N'Uruca'),
(N'10905',N'109',N'Piedades'),
(N'10906',N'109',N'Brasil'),
(N'11001',N'110',N'Alajuelita'),
(N'11002',N'110',N'San Josecito'),
(N'11003',N'110',N'San Antonio'),
(N'11004',N'110',N'Concepción'),
(N'11005',N'110',N'San Felipe'),
(N'11101',N'111',N'San Isidro'),
(N'11102',N'111',N'San Rafael'),
(N'11103',N'111',N'Dulce Nombre de Jesús'),
(N'11104',N'111',N'Patalillo'),
(N'11105',N'111',N'Cascajal'),
(N'11201',N'112',N'San Ignacio'),
(N'11202',N'112',N'Guaitil'),
(N'11203',N'112',N'Palmichal'),
(N'11204',N'112',N'Cangrejal'),
(N'11205',N'112',N'Sabanillas'),
(N'11301',N'113',N'San Juan'),
(N'11302',N'113',N'Cinco Esquinas'),
(N'11303',N'113',N'Anselmo Llorente'),
(N'11304',N'113',N'León XIII'),
(N'11305',N'113',N'Colima'),
(N'11401',N'114',N'San Vicente'),
(N'11402',N'114',N'San Jerónimo'),
(N'11403',N'114',N'La Trinidad'),
(N'11501',N'115',N'San Pedro'),
(N'11502',N'115',N'Sabanilla'),
(N'11503',N'115',N'Mercedes'),
(N'11504',N'115',N'San Rafael'),
(N'11601',N'116',N'San Pablo'),
(N'11602',N'116',N'San Pedro'),
(N'11603',N'116',N'San Juan de Mata'),
(N'11604',N'116',N'San Luis'),
(N'11605',N'116',N'Carara'),
(N'11701',N'117',N'Santa María'),
(N'11702',N'117',N'Jardín'),
(N'11703',N'117',N'Copey'),
(N'11801',N'118',N'Curridabat'),
(N'11802',N'118',N'Granadilla'),
(N'11803',N'118',N'Sánchez'),
(N'11804',N'118',N'Tirrases'),
(N'11901',N'119',N'San Isidro de El General'),
(N'11902',N'119',N'El General'),
(N'11903',N'119',N'Daniel Flores'),
(N'11904',N'119',N'Rivas'),
(N'11905',N'119',N'San Pedro'),
(N'11906',N'119',N'Platanares'),
(N'11907',N'119',N'Pejivalle'),
(N'11908',N'119',N'Cajón'),
(N'11909',N'119',N'Barú'),
(N'11910',N'119',N'Río Nuevo'),
(N'11911',N'119',N'Páramo'),
(N'11912',N'119',N'La Amistad'),
(N'12001',N'120',N'San Pablo'),
(N'12002',N'120',N'San Andrés'),
(N'12003',N'120',N'Llano Bonito'),
(N'12004',N'120',N'San Isidro'),
(N'12005',N'120',N'Santa Cruz'),
(N'12006',N'120',N'San Antonio'),
(N'20101',N'201',N'Alajuela'),
(N'20102',N'201',N'San José'),
(N'20103',N'201',N'Carrizal'),
(N'20104',N'201',N'San Antonio'),
(N'20105',N'201',N'Guácima'),
(N'20106',N'201',N'San Isidro'),
(N'20107',N'201',N'Sabanilla'),
(N'20108',N'201',N'San Rafael'),
(N'20109',N'201',N'Río Segundo'),
(N'20110',N'201',N'Desamparados'),
(N'20111',N'201',N'Turrúcares'),
(N'20112',N'201',N'Tambor'),
(N'20113',N'201',N'Garita'),
(N'20114',N'201',N'Sarapiquí'),
(N'20201',N'202',N'San Ramón'),
(N'20202',N'202',N'Santiago'),
(N'20203',N'202',N'San Juan'),
(N'20204',N'202',N'Piedades Norte'),
(N'20205',N'202',N'Piedades Sur'),
(N'20206',N'202',N'San Rafael'),
(N'20207',N'202',N'San Isidro'),
(N'20208',N'202',N'Ángeles'),
(N'20209',N'202',N'Alfaro'),
(N'20210',N'202',N'Volio'),
(N'20211',N'202',N'Concepción'),
(N'20212',N'202',N'Zapotal'),
(N'20213',N'202',N'Peñas Blancas'),
(N'20214',N'202',N'San Lorenzo'),
(N'20301',N'203',N'Grecia'),
(N'20302',N'203',N'San Isidro'),
(N'20303',N'203',N'San José'),
(N'20304',N'203',N'San Roque'),
(N'20305',N'203',N'Tacares'),
(N'20307',N'203',N'Puente de Piedra'),
(N'20308',N'203',N'Bolivar'),
(N'20401',N'204',N'San Mateo'),
(N'20402',N'204',N'Desmonte'),
(N'20403',N'204',N'Jesús María'),
(N'20404',N'204',N'Labrador'),
(N'20501',N'205',N'Atenas'),
(N'20502',N'205',N'Jesús'),
(N'20503',N'205',N'Mercedes'),
(N'20504',N'205',N'San Isidro'),
(N'20505',N'205',N'Concepción'),
(N'20506',N'205',N'San José'),
(N'20507',N'205',N'Santa Eulalia'),
(N'20508',N'205',N'Escobal'),
(N'20601',N'206',N'Naranjo'),
(N'20602',N'206',N'San Miguel'),
(N'20603',N'206',N'San José'),
(N'20604',N'206',N'Cirrí Sur'),
(N'20605',N'206',N'San Jerónimo'),
(N'20606',N'206',N'San Juan'),
(N'20607',N'206',N'El Rosario'),
(N'20608',N'206',N'Palmitos'),
(N'20701',N'207',N'Palmares'),
(N'20702',N'207',N'Zaragoza'),
(N'20703',N'207',N'Buenos Aires'),
(N'20704',N'207',N'Santiago'),
(N'20705',N'207',N'Candelaria'),
(N'20706',N'207',N'Esquipulas'),
(N'20707',N'207',N'La Granja'),
(N'20801',N'208',N'San Pedro'),
(N'20802',N'208',N'San Juan'),
(N'20803',N'208',N'San Rafael'),
(N'20804',N'208',N'Carrillos'),
(N'20805',N'208',N'Sabana Redonda'),
(N'20901',N'209',N'Orotina'),
(N'20902',N'209',N'El Mastate'),
(N'20903',N'209',N'Hacienda Vieja'),
(N'20904',N'209',N'Coyolar'),
(N'20905',N'209',N'La Ceiba'),
(N'21001',N'210',N'Quesada'),
(N'21002',N'210',N'Florencia'),
(N'21003',N'210',N'Buenavista'),
(N'21004',N'210',N'Aguas Zarcas'),
(N'21005',N'210',N'Venecia'),
(N'21006',N'210',N'Pital'),
(N'21007',N'210',N'La Fortuna'),
(N'21008',N'210',N'La Tigra'),
(N'21009',N'210',N'La Palmera'),
(N'21010',N'210',N'Venado'),
(N'21011',N'210',N'Cutris'),
(N'21012',N'210',N'Monterrey'),
(N'21013',N'210',N'Pocosol'),
(N'21101',N'211',N'Zarcero'),
(N'21102',N'211',N'Laguna'),
(N'21103',N'211',N'Tapesco'),
(N'21104',N'211',N'Guadalupe'),
(N'21105',N'211',N'Palmira'),
(N'21106',N'211',N'Zapote'),
(N'21107',N'211',N'Brisas'),
(N'21201',N'212',N'Sarchí Norte'),
(N'21202',N'212',N'Sarchí Sur'),
(N'21203',N'212',N'Toro Amarillo'),
(N'21204',N'212',N'San Pedro'),
(N'21205',N'212',N'Rodríguez'),
(N'21301',N'213',N'Upala'),
(N'21302',N'213',N'Aguas Claras'),
(N'21303',N'213',N'San José O Pizote'),
(N'21304',N'213',N'Bijagua'),
(N'21305',N'213',N'Delicias'),
(N'21306',N'213',N'Dos Ríos'),
(N'21307',N'213',N'Yolillal'),
(N'21308',N'213',N'Canalete'),
(N'21401',N'214',N'Los Chiles'),
(N'21402',N'214',N'Caño Negro'),
(N'21403',N'214',N'El Amparo'),
(N'21404',N'214',N'San Jorge'),
(N'21501',N'215',N'San Rafael'),
(N'21502',N'215',N'Buenavista'),
(N'21503',N'215',N'Cote'),
(N'21504',N'215',N'Katira'),
(N'21601',N'216',N'Río Cuarto'),
(N'21602',N'216',N'Santa Rita'),
(N'21603',N'216',N'Santa Isabel'),
(N'30101',N'301',N'Oriental'),
(N'30102',N'301',N'Occidental'),
(N'30103',N'301',N'Carmen'),
(N'30104',N'301',N'San Nicolás'),
(N'30105',N'301',N'Aguacaliente o San Francisco'),
(N'30106',N'301',N'Guadalupe o Arenilla'),
(N'30107',N'301',N'Corralillo'),
(N'30108',N'301',N'Tierra Blanca'),
(N'30109',N'301',N'Dulce Nombre'),
(N'30110',N'301',N'Llano Grande'),
(N'30111',N'301',N'Quebradilla'),
(N'30201',N'302',N'Paraíso'),
(N'30202',N'302',N'Santiago'),
(N'30203',N'302',N'Orosi'),
(N'30204',N'302',N'Cachí'),
(N'30205',N'302',N'Llanos de Santa Lucía'),
(N'30206',N'302',N'Birrisito'),
(N'30301',N'303',N'Tres Ríos'),
(N'30302',N'303',N'San Diego'),
(N'30303',N'303',N'San Juan'),
(N'30304',N'303',N'San Rafael'),
(N'30305',N'303',N'Concepción'),
(N'30306',N'303',N'Dulce Nombre'),
(N'30307',N'303',N'San Ramón'),
(N'30308',N'303',N'Río Azul'),
(N'30401',N'304',N'Juan Viñas'),
(N'30402',N'304',N'Tucurrique'),
(N'30403',N'304',N'Pejibaye'),
(N'30404',N'304',N'La Victoria'),
(N'30501',N'305',N'Turrialba'),
(N'30502',N'305',N'La Suiza'),
(N'30503',N'305',N'Peralta'),
(N'30504',N'305',N'Santa Cruz'),
(N'30505',N'305',N'Santa Teresita'),
(N'30506',N'305',N'Pavones'),
(N'30507',N'305',N'Tuis'),
(N'30508',N'305',N'Tayutic'),
(N'30509',N'305',N'Santa Rosa'),
(N'30510',N'305',N'Tres Equis'),
(N'30511',N'305',N'La Isabel'),
(N'30512',N'305',N'Chirripó'),
(N'30601',N'306',N'Pacayas'),
(N'30602',N'306',N'Cervantes'),
(N'30603',N'306',N'Capellades'),
(N'30701',N'307',N'San Rafael'),
(N'30702',N'307',N'Cot'),
(N'30703',N'307',N'Potrero Cerrado'),
(N'30704',N'307',N'Cipreses'),
(N'30705',N'307',N'Santa Rosa'),
(N'30801',N'308',N'El Tejar'),
(N'30802',N'308',N'San Isidro'),
(N'30803',N'308',N'Tobosi'),
(N'30804',N'308',N'Patio de Agua'),
(N'40101',N'401',N'Heredia'),
(N'40102',N'401',N'Mercedes'),
(N'40103',N'401',N'San Francisco'),
(N'40104',N'401',N'Ulloa'),
(N'40105',N'401',N'Varablanca'),
(N'40201',N'402',N'Barva'),
(N'40202',N'402',N'San Pedro'),
(N'40203',N'402',N'San Pablo'),
(N'40204',N'402',N'San Roque'),
(N'40205',N'402',N'Santa Lucía'),
(N'40206',N'402',N'San José de la Montaña'),
(N'40207',N'402',N'Puente Salas'),
(N'40301',N'403',N'Santo Domingo'),
(N'40302',N'403',N'San Vicente'),
(N'40303',N'403',N'San Miguel'),
(N'40304',N'403',N'Paracito'),
(N'40305',N'403',N'Santo Tomás'),
(N'40306',N'403',N'Santa Rosa'),
(N'40307',N'403',N'Tures'),
(N'40308',N'403',N'Pará'),
(N'40401',N'404',N'Santa Bárbara'),
(N'40402',N'404',N'San Pedro'),
(N'40403',N'404',N'San Juan'),
(N'40404',N'404',N'Jesús'),
(N'40405',N'404',N'Santo Domingo'),
(N'40406',N'404',N'Purabá'),
(N'40501',N'405',N'San Rafael'),
(N'40502',N'405',N'San Josecito'),
(N'40503',N'405',N'Santiago'),
(N'40504',N'405',N'Ángeles'),
(N'40505',N'405',N'Concepción'),
(N'40601',N'406',N'San Isidro'),
(N'40602',N'406',N'San José'),
(N'40603',N'406',N'Concepción'),
(N'40604',N'406',N'San Francisco'),
(N'40701',N'407',N'San Antonio'),
(N'40702',N'407',N'La Ribera'),
(N'40703',N'407',N'La Asunción'),
(N'40801',N'408',N'San Joaquín'),
(N'40802',N'408',N'Barrantes'),
(N'40803',N'408',N'Llorente'),
(N'40901',N'409',N'San Pablo'),
(N'40902',N'409',N'Rincón de Sabanilla'),
(N'41001',N'410',N'Puerto Viejo'),
(N'41002',N'410',N'La Virgen'),
(N'41003',N'410',N'Las Horquetas'),
(N'41004',N'410',N'Llanuras del Gaspar'),
(N'41005',N'410',N'Cureña'),
(N'50101',N'501',N'Liberia'),
(N'50102',N'501',N'Cañas Dulces'),
(N'50103',N'501',N'Mayorga'),
(N'50104',N'501',N'Nacascolo'),
(N'50105',N'501',N'Curubandé'),
(N'50201',N'502',N'Nicoya'),
(N'50202',N'502',N'Mansión'),
(N'50203',N'502',N'San Antonio'),
(N'50204',N'502',N'Quebrada Honda'),
(N'50205',N'502',N'Sámara'),
(N'50206',N'502',N'Nosara'),
(N'50207',N'502',N'Belén de Nosarita'),
(N'50301',N'503',N'Santa Cruz'),
(N'50302',N'503',N'Bolsón'),
(N'50303',N'503',N'Veintisiete de Abril'),
(N'50304',N'503',N'Tempate'),
(N'50305',N'503',N'Cartagena'),
(N'50306',N'503',N'Cuajiniquil'),
(N'50307',N'503',N'Diriá'),
(N'50308',N'503',N'Cabo Velas'),
(N'50309',N'503',N'Tamarindo'),
(N'50401',N'504',N'Bagaces'),
(N'50402',N'504',N'La Fortuna'),
(N'50403',N'504',N'Mogote'),
(N'50404',N'504',N'Río Naranjo'),
(N'50405',N'504',N'Pijije'),
(N'50501',N'505',N'Filadelfia'),
(N'50502',N'505',N'Palmira'),
(N'50503',N'505',N'Sardinal'),
(N'50504',N'505',N'Belén'),
(N'50601',N'506',N'Cañas'),
(N'50602',N'506',N'Palmira'),
(N'50603',N'506',N'San Miguel'),
(N'50604',N'506',N'Bebedero'),
(N'50605',N'506',N'Porozal'),
(N'50701',N'507',N'Las Juntas'),
(N'50702',N'507',N'Sierra'),
(N'50703',N'507',N'San Juan'),
(N'50704',N'507',N'Colorado'),
(N'50801',N'508',N'Tilarán'),
(N'50802',N'508',N'Quebrada Grande'),
(N'50803',N'508',N'Tronadora'),
(N'50804',N'508',N'Santa Rosa'),
(N'50805',N'508',N'Líbano'),
(N'50806',N'508',N'Tierras Morenas'),
(N'50807',N'508',N'Arenal'),
(N'50808',N'508',N'Cabeceras'),
(N'50901',N'509',N'Carmona'),
(N'50902',N'509',N'Santa Rita'),
(N'50903',N'509',N'Zapotal'),
(N'50904',N'509',N'San Pablo'),
(N'50905',N'509',N'Porvenir'),
(N'50906',N'509',N'Bejuco'),
(N'51001',N'510',N'La Cruz'),
(N'51002',N'510',N'Santa Cecilia'),
(N'51003',N'510',N'La Garita'),
(N'51004',N'510',N'Santa Elena'),
(N'51101',N'511',N'Hojancha'),
(N'51102',N'511',N'Monte Romo'),
(N'51103',N'511',N'Puerto Carrillo'),
(N'51104',N'511',N'Huacas'),
(N'51105',N'511',N'Matambú'),
(N'60101',N'601',N'Puntarenas'),
(N'60102',N'601',N'Pitahaya'),
(N'60103',N'601',N'Chomes'),
(N'60104',N'601',N'Lepanto'),
(N'60105',N'601',N'Paquera'),
(N'60106',N'601',N'Manzanillo'),
(N'60107',N'601',N'Guacimal'),
(N'60108',N'601',N'Barranca'),
(N'60110',N'601',N'Isla del Coco'),
(N'60111',N'601',N'Cóbano'),
(N'60112',N'601',N'Chacarita'),
(N'60113',N'601',N'Chira'),
(N'60114',N'601',N'Acapulco'),
(N'60115',N'601',N'El Roble'),
(N'60116',N'601',N'Arancibia'),
(N'60201',N'602',N'Espíritu Santo'),
(N'60202',N'602',N'San Juan Grande'),
(N'60203',N'602',N'Macacona'),
(N'60204',N'602',N'San Rafael'),
(N'60205',N'602',N'San Jerónimo'),
(N'60206',N'602',N'Caldera'),
(N'60301',N'603',N'Buenos Aires'),
(N'60302',N'603',N'Volcán'),
(N'60303',N'603',N'Potrero Grande'),
(N'60304',N'603',N'Boruca'),
(N'60305',N'603',N'Pilas'),
(N'60306',N'603',N'Colinas'),
(N'60307',N'603',N'Chánguena'),
(N'60308',N'603',N'Biolley'),
(N'60309',N'603',N'Brunka'),
(N'60310',N'603',N'Cabagra'),
(N'60401',N'604',N'Miramar'),
(N'60402',N'604',N'La Unión'),
(N'60403',N'604',N'San Isidro'),
(N'60501',N'605',N'Puerto Cortés'),
(N'60502',N'605',N'Palmar'),
(N'60503',N'605',N'Sierpe'),
(N'60504',N'605',N'Bahía Ballena'),
(N'60505',N'605',N'Piedras Blancas'),
(N'60506',N'605',N'Bahía Drake'),
(N'60601',N'606',N'Quepos'),
(N'60602',N'606',N'Savegre'),
(N'60603',N'606',N'Naranjito'),
(N'60701',N'607',N'Golfito'),
(N'60703',N'607',N'Guaycará'),
(N'60704',N'607',N'Pavón'),
(N'60801',N'608',N'San Vito'),
(N'60802',N'608',N'Sabalito'),
(N'60803',N'608',N'Aguabuena'),
(N'60804',N'608',N'Limoncito'),
(N'60805',N'608',N'Pittier'),
(N'60806',N'608',N'Gutiérrez Braun'),
(N'60901',N'609',N'Parrita'),
(N'61001',N'610',N'Corredor'),
(N'61002',N'610',N'La Cuesta'),
(N'61003',N'610',N'Canoas'),
(N'61004',N'610',N'Laurel'),
(N'61101',N'611',N'Jacó'),
(N'61102',N'611',N'Tárcoles'),
(N'61103',N'611',N'Lagunillas'),
(N'61201',N'612',N'Monteverde'),
(N'61301',N'613',N'Puerto Jiménez'),
(N'70101',N'701',N'Limón'),
(N'70102',N'701',N'Valle La Estrella'),
(N'70103',N'701',N'Río Blanco'),
(N'70104',N'701',N'Matama'),
(N'70201',N'702',N'Guápiles'),
(N'70202',N'702',N'Jiménez'),
(N'70203',N'702',N'Rita'),
(N'70204',N'702',N'Roxana'),
(N'70205',N'702',N'Cariari'),
(N'70206',N'702',N'Colorado'),
(N'70207',N'702',N'La Colonia'),
(N'70301',N'703',N'Siquirres'),
(N'70302',N'703',N'Pacuarito'),
(N'70303',N'703',N'Florida'),
(N'70304',N'703',N'Germania'),
(N'70305',N'703',N'El Cairo'),
(N'70306',N'703',N'Alegría'),
(N'70307',N'703',N'Reventazón'),
(N'70401',N'704',N'Bratsi'),
(N'70402',N'704',N'Sixaola'),
(N'70403',N'704',N'Cahuita'),
(N'70404',N'704',N'Telire'),
(N'70501',N'705',N'Matina'),
(N'70502',N'705',N'Batán'),
(N'70503',N'705',N'Carrandí'),
(N'70601',N'706',N'Guácimo'),
(N'70602',N'706',N'Mercedes'),
(N'70603',N'706',N'Pocora'),
(N'70604',N'706',N'Río Jiménez'),
(N'70605',N'706',N'Duacarí');

CREATE TABLE fac.PerfilFiscalVersion(
    IdPerfilFiscal INT IDENTITY(1,1) CONSTRAINT PK_PerfilFiscalVersion PRIMARY KEY,
    IdCliente INT NOT NULL CONSTRAINT FK_PerfilFiscal_Cliente REFERENCES res.Cliente(IdCliente),
    NombreRazonSocial NVARCHAR(160) NOT NULL, NombreComercial NVARCHAR(100) NULL,
    TipoIdentificacion VARCHAR(15) NOT NULL, Identificacion VARCHAR(10) NOT NULL, CodigoActividad CHAR(6) NOT NULL,
    Provincia CHAR(1) NOT NULL, ProvinciaNombre NVARCHAR(80) NOT NULL,
    Canton CHAR(3) NOT NULL, CantonNombre NVARCHAR(80) NOT NULL,
    Distrito CHAR(5) NOT NULL CONSTRAINT FK_PerfilFiscal_Distrito REFERENCES fac.DistritoFiscal(Codigo),
    DistritoNombre NVARCHAR(80) NOT NULL,
    OtrasSenas NVARCHAR(300) NULL, CodigoPaisTelefono VARCHAR(3) NOT NULL, Telefono VARCHAR(20) NOT NULL,
    Correo VARCHAR(150) NOT NULL, FechaRegistroUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    RegistradoPor INT NOT NULL CONSTRAINT FK_PerfilFiscal_Usuario REFERENCES seg.Usuario(IdUsuario),
    CONSTRAINT CK_PerfilFiscal_Tipo CHECK(TipoIdentificacion IN ('CEDULA','JURIDICA')),
    CONSTRAINT CK_PerfilFiscal_Ubicacion CHECK(LEFT(Canton,1)=Provincia AND LEFT(Distrito,3)=Canton)
);
-- Ampliación sin pérdida: conserva nombres extranjeros Unicode al copiarlos al encabezado histórico.
ALTER TABLE fac.Factura ALTER COLUMN ReceptorNombre NVARCHAR(160) NOT NULL;
-- El índice legado también incluía notas de crédito. Se conserva la unicidad de la factura vigente, excluyendo NC.
IF NOT EXISTS (SELECT 1 FROM sys.indexes i WHERE i.object_id=OBJECT_ID('fac.Factura') AND i.name='UX_Factura_ReservaVigente'
    AND i.is_unique=1 AND i.is_unique_constraint=0 AND i.is_primary_key=0
    AND (SELECT COUNT(*) FROM sys.index_columns c WHERE c.object_id=i.object_id AND c.index_id=i.index_id AND c.key_ordinal>0)=1
    AND EXISTS(SELECT 1 FROM sys.index_columns c JOIN sys.columns col ON col.object_id=c.object_id AND col.column_id=c.column_id
               WHERE c.object_id=i.object_id AND c.index_id=i.index_id AND c.key_ordinal=1 AND col.name='IdReserva'))
    THROW 51506,N'El índice de factura vigente no coincide con el esperado: revise sus dependencias antes de continuar.',1;
CREATE UNIQUE INDEX UX_Factura_ReservaVigente ON fac.Factura(IdReserva)
    WHERE Estado<>'ANULADA' AND TipoDocumento<>'NC' WITH (DROP_EXISTING=ON);
CREATE INDEX IX_PerfilFiscal_Cliente ON fac.PerfilFiscalVersion(IdCliente, IdPerfilFiscal);
CREATE TABLE fac.PerfilFiscalCliente(
    IdCliente INT NOT NULL CONSTRAINT PK_PerfilFiscalCliente PRIMARY KEY CONSTRAINT FK_PerfilFiscalActual_Cliente REFERENCES res.Cliente(IdCliente),
    IdPerfilFiscal INT NOT NULL CONSTRAINT FK_PerfilFiscalActual_Version REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal)
);
CREATE TABLE fac.PreferenciaFacturaReserva(
    IdReserva INT NOT NULL CONSTRAINT PK_PreferenciaFacturaReserva PRIMARY KEY CONSTRAINT FK_PreferenciaFactura_Reserva REFERENCES res.Reserva(IdReserva),
    Modalidad VARCHAR(24) NOT NULL CONSTRAINT CK_PreferenciaFactura_Modalidad CHECK(Modalidad IN ('NORMAL','ELECTRONICA_SIMULADA')),
    IdPerfilFiscal INT NULL CONSTRAINT FK_PreferenciaFactura_Perfil REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal),
    ModificadoPor INT NOT NULL CONSTRAINT FK_PreferenciaFactura_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    CONSTRAINT CK_PreferenciaFactura_Electronica CHECK(Modalidad<>'ELECTRONICA_SIMULADA' OR IdPerfilFiscal IS NOT NULL)
);
CREATE TABLE fac.DatosComprobante(
    IdFactura INT NOT NULL CONSTRAINT PK_DatosComprobante PRIMARY KEY CONSTRAINT FK_DatosComprobante_Factura REFERENCES fac.Factura(IdFactura),
    Modalidad VARCHAR(24) NOT NULL CONSTRAINT CK_DatosComprobante_Modalidad CHECK(Modalidad IN ('NORMAL','ELECTRONICA_SIMULADA')),
    IdPerfilFiscal INT NULL CONSTRAINT FK_DatosComprobante_Perfil REFERENCES fac.PerfilFiscalVersion(IdPerfilFiscal),
    EmisorJson NVARCHAR(MAX) NOT NULL CONSTRAINT CK_DatosComprobante_Emisor CHECK(ISJSON(EmisorJson)=1),
    PagosJson NVARCHAR(MAX) NOT NULL CONSTRAINT CK_DatosComprobante_Pagos CHECK(ISJSON(PagosJson)=1),
    FechaEmisionUtc DATETIME2(0) NOT NULL DEFAULT SYSUTCDATETIME()
);
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER VIEW fac.vPerfilFiscal
AS
SELECT f.IdPerfilFiscal, f.IdCliente, f.NombreRazonSocial, f.NombreComercial, f.TipoIdentificacion, f.Identificacion,
       f.CodigoActividad, f.Provincia, f.ProvinciaNombre, f.Canton, f.CantonNombre,
       f.Distrito, f.DistritoNombre, f.OtrasSenas, f.CodigoPaisTelefono, f.Telefono, f.Correo, f.FechaRegistroUtc
FROM fac.PerfilFiscalVersion f;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_TerritorioFiscal @Provincia CHAR(1)=NULL, @Canton CHAR(3)=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Provincia IS NULL AND @Canton IS NULL SELECT Codigo,Nombre FROM fac.ProvinciaFiscal ORDER BY Codigo;
    ELSE IF @Canton IS NULL SELECT Codigo,Nombre FROM fac.CantonFiscal WHERE Provincia=@Provincia ORDER BY Nombre;
    ELSE SELECT d.Codigo,d.Nombre FROM fac.DistritoFiscal d JOIN fac.CantonFiscal c ON c.Codigo=d.Canton
         WHERE d.Canton=@Canton AND c.Provincia=@Provincia ORDER BY d.Nombre;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ObtenerPerfilFiscal @IdCliente INT, @IdUsuario INT, @Propio BIT=0, @Version INT=NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @Propio=1 AND @IdCliente<>@IdUsuario THROW 50101, N'No autorizado.', 1;
    IF @Propio=0 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','V';
    SELECT v.* FROM fac.vPerfilFiscal v
    WHERE v.IdCliente=@IdCliente AND v.IdPerfilFiscal=COALESCE(@Version,(SELECT IdPerfilFiscal FROM fac.PerfilFiscalCliente WHERE IdCliente=@IdCliente));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_GuardarPerfilFiscal
    @IdCliente INT, @IdUsuario INT, @Propio BIT=0, @NombreRazonSocial NVARCHAR(160), @TipoIdentificacion VARCHAR(15),
    @Identificacion VARCHAR(20), @CodigoActividad VARCHAR(6), @Provincia CHAR(1), @Canton CHAR(3), @Distrito CHAR(5),
    @CodigoPaisTelefono VARCHAR(4), @Telefono VARCHAR(30), @Correo VARCHAR(150), @NombreComercial NVARCHAR(100)=NULL,
    @OtrasSenas NVARCHAR(300)=NULL, @VersionEsperada INT=NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Propio=1 AND @IdCliente<>@IdUsuario THROW 50101, N'No autorizado.', 1;
    IF @Propio=0 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','E';
    SET @NombreRazonSocial=LTRIM(RTRIM(@NombreRazonSocial)); SET @NombreComercial=NULLIF(LTRIM(RTRIM(@NombreComercial)),'');
    SET @Identificacion=UPPER(REPLACE(REPLACE(LTRIM(RTRIM(@Identificacion)),'-',''),' ',''));
    SET @Correo=LOWER(LTRIM(RTRIM(@Correo)));
    IF LEN(ISNULL(@NombreRazonSocial,''))<2 THROW 50320, N'Indique el nombre o razón social del receptor.', 1;
    IF @TipoIdentificacion IS NULL OR @TipoIdentificacion NOT IN ('CEDULA','JURIDICA') THROW 50320, N'Tipo de identificación fiscal inválido.', 1;
    IF (@TipoIdentificacion='CEDULA' AND (LEN(@Identificacion)<>9 OR @Identificacion COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%' OR LEFT(@Identificacion,1)='0'))
       OR (@TipoIdentificacion='JURIDICA' AND (LEN(@Identificacion)<>10 OR LEFT(@Identificacion,4) COLLATE Latin1_General_100_BIN2 LIKE '%[^0-9]%'
          OR LEFT(@Identificacion,1)='0' OR RIGHT(@Identificacion,6) COLLATE Latin1_General_100_BIN2 LIKE '%[^A-Z0-9]%'))
        THROW 50320, N'La identificación no corresponde al formato físico o jurídico elegido.', 1;
    IF @TipoIdentificacion='CEDULA' AND @NombreRazonSocial LIKE '%[0-9]%' THROW 50320, N'El nombre de una persona física no admite números.', 1;
    IF LEN(ISNULL(@CodigoActividad,''))<>6 OR @CodigoActividad LIKE '%[^0-9]%' OR @CodigoActividad='000000'
        THROW 50320, N'La actividad económica debe tener seis dígitos y no ser cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM fac.DistritoFiscal d JOIN fac.CantonFiscal c ON c.Codigo=d.Canton
                   WHERE d.Codigo=@Distrito AND c.Codigo=@Canton AND c.Provincia=@Provincia)
        THROW 50321, N'La provincia, el cantón y el distrito no forman una dirección válida.', 1;
    IF LEN(ISNULL(@Telefono,'')) NOT BETWEEN 8 AND 20 OR @Telefono LIKE '%[^0-9]%'
       OR LEN(ISNULL(@CodigoPaisTelefono,'')) NOT BETWEEN 1 AND 3 OR @CodigoPaisTelefono LIKE '%[^0-9]%' OR LEFT(@CodigoPaisTelefono,1)='0'
        THROW 50320, N'El teléfono o su código de país no son válidos.', 1;
    IF ISNULL(@Correo,'') NOT LIKE '%_@_%._%' OR @Correo LIKE '% %' THROW 50320, N'El correo de facturación no es válido.', 1;
    DECLARE @Cliente INT, @Actual INT, @Nuevo INT;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Cliente=IdCliente FROM res.Cliente WITH(UPDLOCK,HOLDLOCK) WHERE IdCliente=@IdCliente;
        IF @Cliente IS NULL THROW 50030, N'El cliente no existe.', 1;
        SELECT @Actual=IdPerfilFiscal FROM fac.PerfilFiscalCliente WITH(UPDLOCK,HOLDLOCK) WHERE IdCliente=@IdCliente;
        -- Idempotencia: guardar otra vez exactamente los mismos datos reutiliza la revisión.
        IF EXISTS (SELECT 1 FROM fac.PerfilFiscalVersion WHERE IdPerfilFiscal=@Actual
            AND NombreRazonSocial COLLATE Latin1_General_100_BIN2=@NombreRazonSocial COLLATE Latin1_General_100_BIN2
            AND ISNULL(NombreComercial,'') COLLATE Latin1_General_100_BIN2=ISNULL(@NombreComercial,'') COLLATE Latin1_General_100_BIN2
            AND TipoIdentificacion=@TipoIdentificacion AND Identificacion=@Identificacion AND CodigoActividad=@CodigoActividad
            AND Provincia=@Provincia AND Canton=@Canton AND Distrito=@Distrito
            AND ISNULL(OtrasSenas,'') COLLATE Latin1_General_100_BIN2=ISNULL(@OtrasSenas,'') COLLATE Latin1_General_100_BIN2
            AND CodigoPaisTelefono=@CodigoPaisTelefono AND Telefono=@Telefono AND Correo=@Correo)
            SET @Nuevo=@Actual;
        ELSE
        BEGIN
            IF ISNULL(@Actual,0)<>ISNULL(@VersionEsperada,0) THROW 50322, N'Los datos fiscales cambiaron. Vuelva a consultarlos antes de guardar.', 1;
            INSERT fac.PerfilFiscalVersion(IdCliente,NombreRazonSocial,NombreComercial,TipoIdentificacion,Identificacion,CodigoActividad,
                Provincia,ProvinciaNombre,Canton,CantonNombre,Distrito,DistritoNombre,OtrasSenas,CodigoPaisTelefono,Telefono,Correo,RegistradoPor)
            VALUES(@IdCliente,@NombreRazonSocial,@NombreComercial,@TipoIdentificacion,@Identificacion,@CodigoActividad,
                @Provincia,(SELECT Nombre FROM fac.ProvinciaFiscal WHERE Codigo=@Provincia),
                @Canton,(SELECT Nombre FROM fac.CantonFiscal WHERE Codigo=@Canton),
                @Distrito,(SELECT Nombre FROM fac.DistritoFiscal WHERE Codigo=@Distrito),@OtrasSenas,@CodigoPaisTelefono,@Telefono,@Correo,@IdUsuario);
            SET @Nuevo=SCOPE_IDENTITY();
            UPDATE fac.PerfilFiscalCliente SET IdPerfilFiscal=@Nuevo WHERE IdCliente=@IdCliente;
            IF @@ROWCOUNT=0 INSERT fac.PerfilFiscalCliente VALUES(@IdCliente,@Nuevo);
            INSERT aud.Bitacora(Tabla,Operacion,IdRegistro,DatosNuevos,IdUsuario)
            VALUES('fac.PerfilFiscalVersion','INSERT',@Nuevo,
                (SELECT @IdCliente AS IdCliente,@Actual AS RevisionAnterior,@Nuevo AS RevisionNueva FOR JSON PATH,WITHOUT_ARRAY_WRAPPER),@IdUsuario);
        END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT * FROM fac.vPerfilFiscal WHERE IdPerfilFiscal=@Nuevo;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_GuardarPreferenciaReserva
    @IdReserva INT, @Modalidad VARCHAR(24), @IdPerfilFiscal INT=NULL, @IdUsuario INT, @Propio BIT=0, @Crear BIT=0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT,@Estado VARCHAR(12),@Creador INT;
    IF @Modalidad IS NULL OR @Modalidad NOT IN ('NORMAL','ELECTRONICA_SIMULADA') THROW 50323,N'Elija factura normal o electrónica simulada.',1;
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @Cliente=IdCliente,@Estado=Estado,@Creador=CreadoPor FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
        IF @Cliente IS NULL THROW 50030,N'La reservación no existe.',1;
        IF @Propio=1 AND @Cliente<>@IdUsuario THROW 50101,N'No autorizado.',1;
        IF @Propio=0
        BEGIN
            IF @Crear=1 AND @Creador=@IdUsuario AND NOT EXISTS(SELECT 1 FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva)
                EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','C';
            ELSE EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','E';
        END;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT') THROW 50324,N'La reservación está cerrada: no se cambian sus datos de facturación.',1;
        IF @Propio=1 AND @Estado='CHECKOUT' THROW 50324,N'La corrección de una factura posterior a la salida debe gestionarse con el hotel.',1;
        IF EXISTS(SELECT 1 FROM fac.Factura WHERE IdReserva=@IdReserva AND Estado<>'ANULADA' AND TipoDocumento<>'NC')
            THROW 50324,N'Ya existe un comprobante vigente: sus datos históricos no se modifican.',1;
        IF @Modalidad='ELECTRONICA_SIMULADA' AND @IdPerfilFiscal IS NULL THROW 50325,N'Complete y guarde los datos fiscales para la factura electrónica simulada.',1;
        IF @IdPerfilFiscal IS NOT NULL AND NOT EXISTS(SELECT 1 FROM fac.PerfilFiscalVersion WHERE IdPerfilFiscal=@IdPerfilFiscal AND IdCliente=@Cliente)
            THROW 50325,N'El perfil fiscal no pertenece al cliente de esta reservación.',1;
        UPDATE fac.PreferenciaFacturaReserva SET Modalidad=@Modalidad,IdPerfilFiscal=@IdPerfilFiscal,ModificadoPor=@IdUsuario,FechaUtc=SYSUTCDATETIME()
        WHERE IdReserva=@IdReserva;
        IF @@ROWCOUNT=0 INSERT fac.PreferenciaFacturaReserva(IdReserva,Modalidad,IdPerfilFiscal,ModificadoPor)
            VALUES(@IdReserva,@Modalidad,@IdPerfilFiscal,@IdUsuario);
        INSERT aud.Bitacora(Tabla,Operacion,IdRegistro,DatosNuevos,IdUsuario)
        VALUES('fac.PreferenciaFacturaReserva','UPDATE',@IdReserva,
            (SELECT @Modalidad AS Modalidad,@IdPerfilFiscal AS IdPerfilFiscal FOR JSON PATH,WITHOUT_ARRAY_WRAPPER),@IdUsuario);
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK TRANSACTION; THROW; END CATCH;
    SELECT Modalidad,IdPerfilFiscal FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_PreferenciaReserva @IdReserva INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ISNULL(p.Modalidad,'NORMAL') AS Modalidad,p.IdPerfilFiscal
    FROM res.Reserva r LEFT JOIN fac.PreferenciaFacturaReserva p ON p.IdReserva=r.IdReserva WHERE r.IdReserva=@IdReserva;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_EmisorConfigurado
AS
BEGIN
    SET NOCOUNT ON;
    SELECT i.NombreHotel,CASE WHEN p.Valor>0 THEN CONVERT(VARCHAR(12),CAST(p.Valor AS BIGINT)) END AS Identificacion,
           i.Telefono,i.Correo,i.Direccion
    FROM adm.InformacionHotel i LEFT JOIN dbo.Parametro p ON p.Clave='FE_IDENTIFICACION_EMISOR';
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_DatosComprobante @IdFactura INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA') AS Modalidad,
           CONCAT(IIF(d.Modalidad='NORMAL','INT-','SIM-'),f.NumeroFactura) AS IdentificadorPublico,
           (SELECT v.* FROM fac.vPerfilFiscal v WHERE v.IdPerfilFiscal=d.IdPerfilFiscal FOR JSON PATH,WITHOUT_ARRAY_WRAPPER) AS PerfilFiscalJson,
           d.EmisorJson,d.PagosJson,d.FechaEmisionUtc
    FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura WHERE f.IdFactura=@IdFactura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ListarSimulacionesPendientes @Maximo INT=10
AS
BEGIN
    SET NOCOUNT ON;
    IF @Maximo<1 OR @Maximo>50 SET @Maximo=10;
    SELECT TOP(@Maximo) f.IdFactura FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
    WHERE f.EstadoHacienda IN ('PENDIENTE','ENVIADA') AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL'
    ORDER BY IIF(f.EstadoHacienda='ENVIADA',0,1),f.IdFactura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_ModalidadesFacturas @IdsJson NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    IF ISNULL(ISJSON(@IdsJson),0)<>1 THROW 50320,N'La lista de comprobantes no es válida.',1;
    SELECT f.IdFactura,ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA') AS Modalidad,
           CONCAT(IIF(d.Modalidad='NORMAL','INT-','SIM-'),f.NumeroFactura) AS IdentificadorPublico
    FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
    WHERE f.IdFactura IN (SELECT TRY_CAST(value AS INT) FROM OPENJSON(@IdsJson));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER fac.trg_PerfilFiscal_Inmutable ON fac.PerfilFiscalVersion INSTEAD OF UPDATE,DELETE
AS THROW 50326,N'El perfil fiscal histórico es inmutable: guarde una nueva versión.',1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER fac.trg_DatosComprobante_Inmutable ON fac.DatosComprobante INSTEAD OF UPDATE,DELETE
AS THROW 50326,N'Los datos históricos de un comprobante son inmutables.',1;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT=1;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        -- La 015 conserva la transición de la nueva 014. Una 014 antigua sin control sigue estricta.
        IF OBJECT_ID('res.ActivacionPoliticaCancelacion','U') IS NOT NULL
         SELECT @Activada=Activa FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
        IF @AceptaPolitica=1 AND @VersionPoliticaAceptada=2 SET @VersionNueva=2;
        ELSE IF @Activada=0 AND @VersionPoliticaAceptada IS NULL AND ISNULL(@AceptaPolitica,0)=0 SET @VersionNueva=1;
        ELSE THROW 50310,N'Debe aceptar o comunicar la política de cancelaciones vigente (versión 2).',1;
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        SET @CreacionUtc = SYSUTCDATETIME();
        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor, VersionPoliticaCancelacion, FechaCreacionPoliticaUtc, FechaCheckInPoliticaUtc)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario, @VersionNueva,
                IIF(@VersionNueva=2,@CreacionUtc,NULL),IIF(@VersionNueva=2,@CheckInUtc,NULL));
        SET @IdReserva = SCOPE_IDENTITY();
        DECLARE @PerfilPropio BIT = IIF(@Canal='RECEPCION',0,1);
        EXEC fac.sp_GuardarPreferenciaReserva @IdReserva=@IdReserva, @Modalidad=@ModalidadComprobante,
            @IdPerfilFiscal=@IdPerfilFiscal, @IdUsuario=@IdUsuario, @Propio=@PerfilPropio, @Crear=1;
        IF @VersionNueva=2 INSERT res.AceptacionPoliticaCancelacion(IdReserva, Version, IdCliente, IdUsuario, Canal, Evidencia, FechaUtc)
        VALUES (@IdReserva, 2, @IdCliente, @IdUsuario, @Canal,
            IIF(@Canal = 'RECEPCION', 'EMPLEADO_CONFIRMA_COMUNICACION_VERBAL', 'CLIENTE_ACEPTA_EXPRESAMENTE'), @CreacionUtc);

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', FORMAT(r.Total, 'N2'), N'. Anticipo requerido: ', FORMAT(r.AnticipoRequerido, 'N2'),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE res.sp_ConvertirCotizacion
    @IdCotizacion INT, @IdCliente INT = NULL, @Canal VARCHAR(10) = 'RECEPCION', @IdUsuario INT, @IdReserva INT = NULL OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Estado VARCHAR(10), @Vence DATE, @Cliente INT, @Entrada DATE, @Salida DATE, @Codigo VARCHAR(12),
            @CodigoDesc VARCHAR(30), @Json VARCHAR(MAX), @Obs VARCHAR(500);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COTIZACIONES', 'E';
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = c.Estado, @Vence = c.FechaVencimiento, @Cliente = ISNULL(@IdCliente, c.IdCliente), @Entrada = c.FechaEntrada,
               @Salida = c.FechaSalida, @Codigo = c.CodigoCotizacion, @CodigoDesc = d.Codigo
        FROM res.Cotizacion c WITH (UPDLOCK, HOLDLOCK)
        LEFT JOIN res.Descuento d ON d.IdDescuento = c.IdDescuento AND d.Clase = 'PROMOCION'
        WHERE c.IdCotizacion = @IdCotizacion;
        IF @Estado IS NULL THROW 50290, N'La cotización no existe.', 1;
        IF @Estado <> 'PENDIENTE' THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        IF @Vence < CAST(SYSDATETIME() AS DATE)
            THROW 50295, N'La cotización está vencida: edítela para recalcular precios y renovar su vigencia.', 1;
        IF @Cliente IS NULL
            THROW 50299, N'Registre o seleccione al cliente antes de convertir la cotización en reservación.', 1;
        SET @Json = (SELECT CAST(NULL AS INT) AS IdHabitacion, l.IdTipoHabitacion, l.Adultos, l.Ninos
                     FROM res.CotizacionHabitacion l
                     JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10),(11),(12),(13),(14),(15),(16),(17),(18),(19),(20)) n(N)
                       ON n.N <= l.Cantidad
                     WHERE l.IdCotizacion = @IdCotizacion
                     ORDER BY l.IdLinea, n.N
                     FOR JSON PATH, INCLUDE_NULL_VALUES);
        SET @Obs = CONCAT('Reservación creada desde la cotización ', @Codigo);
        EXEC res.sp_CrearReserva @IdCliente = @Cliente, @FechaEntrada = @Entrada, @FechaSalida = @Salida, @Canal = @Canal,
                                 @Habitaciones = @Json, @CodigoDescuento = @CodigoDesc, @Observaciones = @Obs,
                                 @IdUsuario = @IdUsuario, @IdReserva = @IdReserva OUTPUT, @VersionPoliticaAceptada = @VersionPoliticaAceptada, @AceptaPolitica = @AceptaPolitica, @ModalidadComprobante=@ModalidadComprobante, @IdPerfilFiscal=@IdPerfilFiscal;
        UPDATE res.Cotizacion SET Estado = 'ACEPTADA', IdReserva = @IdReserva, IdCliente = @Cliente,
                                  ModificadoPor = @IdUsuario, FechaModificacion = SYSDATETIME()
        WHERE IdCotizacion = @IdCotizacion AND Estado = 'PENDIENTE';
        IF @@ROWCOUNT = 0 THROW 50294, N'La cotización ya fue aceptada o rechazada.', 1;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE fac.sp_EmitirComprobante
    @IdReserva INT, @TipoFactura VARCHAR(12), @Lineas fac.tp_LineaFactura READONLY, @IdUsuario INT,
    @IdFacturaReferencia INT, @RazonReferencia VARCHAR(180), @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @TipoDoc VARCHAR(2), @Cons CHAR(20), @Clave CHAR(50), @TipoIdRec VARCHAR(15);
    IF @@TRANCOUNT = 0 THROW 50175, N'La emisión de comprobantes debe hacerse dentro de una transacción.', 1;
    IF NOT EXISTS (SELECT 1 FROM @Lineas) THROW 50172, N'Un comprobante necesita al menos una línea.', 1;
    DECLARE @Modalidad VARCHAR(24)='NORMAL', @Perfil INT, @Cliente INT, @Emisor NVARCHAR(MAX), @Pagos NVARCHAR(MAX);
    SELECT @Cliente=IdCliente FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
    IF @Cliente IS NULL THROW 50030,N'La reservación no existe.',1;
    IF @IdFacturaReferencia IS NULL
        SELECT @Modalidad=Modalidad,@Perfil=IdPerfilFiscal FROM fac.PreferenciaFacturaReserva WHERE IdReserva=@IdReserva;
    ELSE
    BEGIN
        SET @Modalidad='ELECTRONICA_SIMULADA';
        SELECT @Modalidad=Modalidad,@Perfil=IdPerfilFiscal,@Emisor=EmisorJson,@Pagos=PagosJson
        FROM fac.DatosComprobante WHERE IdFactura=@IdFacturaReferencia;
    END;
    IF @Modalidad='ELECTRONICA_SIMULADA' AND @Perfil IS NULL AND @IdFacturaReferencia IS NULL
        THROW 50325,N'Complete los datos fiscales antes de emitir la factura electrónica simulada.',1;
    IF @Emisor IS NULL
        SET @Emisor=(SELECT i.NombreHotel,CASE WHEN p.Valor>0 THEN CONVERT(VARCHAR(12),CAST(p.Valor AS BIGINT)) END AS Identificacion,
            i.Telefono,i.Correo,i.Direccion FROM adm.InformacionHotel i LEFT JOIN dbo.Parametro p ON p.Clave='FE_IDENTIFICACION_EMISOR'
            FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES);
    IF ISNULL(ISJSON(@Emisor),0)<>1 SET @Emisor=N'{}';
    IF NULLIF(JSON_VALUE(@Emisor,'$.NombreHotel'),'') IS NULL THROW 50328,N'Configure el nombre real del hotel antes de emitir un comprobante.',1;
    IF @Modalidad='ELECTRONICA_SIMULADA' AND @IdFacturaReferencia IS NULL AND NULLIF(JSON_VALUE(@Emisor,'$.Identificacion'),'') IS NULL
        THROW 50328,N'Configure la identificación del emisor antes de emitir una factura electrónica simulada.',1;
    IF @Pagos IS NULL
        SET @Pagos=(SELECT TipoMovimiento,Metodo,Monto,Fecha FROM res.Pago WHERE IdReserva=@IdReserva AND Anulado=0 ORDER BY IdPago FOR JSON PATH);
    SELECT @TipoIdRec = COALESCE(pf.TipoIdentificacion COLLATE DATABASE_DEFAULT,pe.TipoIdentificacion COLLATE DATABASE_DEFAULT)
    FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente LEFT JOIN fac.PerfilFiscalVersion pf ON pf.IdPerfilFiscal=@Perfil WHERE r.IdReserva = @IdReserva;
    SET @TipoDoc = CASE WHEN @IdFacturaReferencia IS NOT NULL THEN 'NC'
                        WHEN @Modalidad='NORMAL' THEN 'TE' WHEN @TipoIdRec IN ('CEDULA','JURIDICA','DIMEX') THEN 'FE' ELSE 'TE' END;
    EXEC fac.sp_ReservarNumeracion @TipoDoc, @Ahora, @Cons OUTPUT, @Clave OUTPUT;

    INSERT fac.Factura(TipoDocumento, Consecutivo, Clave, CodigoActividad, IdReserva, IdCliente,
                       ReceptorNombre, ReceptorTipoId, ReceptorIdentificacion, ReceptorCorreo, TipoFactura,
                       IdFacturaReferencia, CodigoReferencia, RazonReferencia, FechaEmision,
                       Subtotal, Descuento, Impuesto, Total, EmitidaPor)
    SELECT @TipoDoc, @Cons, @Clave, RIGHT(CONCAT('000000', CAST(dbo.fn_Param('FE_CODIGO_ACTIVIDAD') AS INT)), 6),
           r.IdReserva, r.IdCliente,
           -- la nota de crédito conserva el receptor del comprobante que anula
           COALESCE(o.ReceptorNombre COLLATE DATABASE_DEFAULT, pf.NombreRazonSocial COLLATE DATABASE_DEFAULT,
               CONCAT(pe.Nombre, ' ', pe.Apellidos) COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorTipoId COLLATE DATABASE_DEFAULT, pf.TipoIdentificacion COLLATE DATABASE_DEFAULT, pe.TipoIdentificacion COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorIdentificacion COLLATE DATABASE_DEFAULT, pf.Identificacion COLLATE DATABASE_DEFAULT, pe.Identificacion COLLATE DATABASE_DEFAULT),
           COALESCE(o.ReceptorCorreo COLLATE DATABASE_DEFAULT, pf.Correo COLLATE DATABASE_DEFAULT, pe.Correo COLLATE DATABASE_DEFAULT), @TipoFactura,
           @IdFacturaReferencia, IIF(@IdFacturaReferencia IS NULL, NULL, '01'), @RazonReferencia, @Ahora,
           t.Sub, t.Des, t.Imp, t.Sub - t.Des + t.Imp, @IdUsuario
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    LEFT JOIN fac.PerfilFiscalVersion pf ON pf.IdPerfilFiscal=@Perfil
    LEFT JOIN fac.Factura o ON o.IdFactura = @IdFacturaReferencia
    CROSS JOIN (SELECT CAST(SUM(CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2))) AS DECIMAL(18,2)) AS Sub,
                       CAST(SUM(MontoDescuento) AS DECIMAL(18,2)) AS Des,
                       CAST(SUM(CAST(ROUND((CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) - MontoDescuento) * PorcentajeImpuesto / 100, 2)
                                AS DECIMAL(12,2))) AS DECIMAL(18,2)) AS Imp
                FROM @Lineas) t
    WHERE r.IdReserva = @IdReserva;
    SET @IdFactura = SCOPE_IDENTITY();
    INSERT fac.DatosComprobante(IdFactura,Modalidad,IdPerfilFiscal,EmisorJson,PagosJson)
    VALUES(@IdFactura,@Modalidad,@Perfil,@Emisor,ISNULL(@Pagos,N'[]'));

    INSERT fac.FacturaDetalle(IdFactura, NumeroLinea, TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
                              IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto,
                              IdReservaHabitacion, IdPedido)
    SELECT @IdFactura, ROW_NUMBER() OVER (ORDER BY Orden), TipoLinea, CodigoCabys, Descripcion, Cantidad, UnidadMedida, PrecioUnitario,
           IdDescuento, PorcentajeDescuento, MontoDescuento, NaturalezaDescuento, PorcentajeImpuesto, IdReservaHabitacion, IdPedido
    FROM @Lineas;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

CREATE OR ALTER PROCEDURE fac.sp_RegistrarEstadoHacienda
    @IdFactura INT, @EstadoHacienda VARCHAR(10), @XmlComprobante VARBINARY(MAX) = NULL, @XmlRespuesta VARBINARY(MAX) = NULL,
    @Mensaje VARCHAR(500) = NULL, @MedioPago CHAR(2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS(SELECT 1 FROM fac.DatosComprobante WHERE IdFactura=@IdFactura AND Modalidad='NORMAL')
        THROW 50329,N'Una factura normal no utiliza el procesamiento electrónico simulado.',1;
    UPDATE fac.Factura
    SET EstadoHacienda         = @EstadoHacienda,
        XmlComprobante         = ISNULL(@XmlComprobante, XmlComprobante),
        MedioPago              = ISNULL(@MedioPago, MedioPago),
        XmlRespuesta           = ISNULL(@XmlRespuesta, XmlRespuesta),
        MensajeHacienda        = ISNULL(@Mensaje, MensajeHacienda),
        FechaEnvioHacienda     = IIF(@EstadoHacienda = 'ENVIADA', SYSDATETIME(), FechaEnvioHacienda),
        FechaRespuestaHacienda = IIF(@EstadoHacienda IN ('ACEPTADA','RECHAZADA'), SYSDATETIME(), FechaRespuestaHacienda)
    WHERE IdFactura = @IdFactura;
    IF @@ROWCOUNT = 0 THROW 50177, N'El comprobante no existe.', 1;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO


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
           (SELECT COUNT(*) FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
            WHERE f.EstadoHacienda IN ('PENDIENTE','ENVIADA') AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL') AS ComprobantesSinRespuesta,
           (SELECT COUNT(*) FROM fac.Factura f LEFT JOIN fac.DatosComprobante d ON d.IdFactura=f.IdFactura
            WHERE f.EstadoHacienda='RECHAZADA' AND ISNULL(d.Modalidad,'ELECTRONICA_SIMULADA')<>'NORMAL') AS ComprobantesRechazados;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF EXISTS(SELECT 1 FROM #Control015 WHERE Facturas<>(SELECT COUNT_BIG(*) FROM fac.Factura)
    OR Reservas<>(SELECT COUNT_BIG(*) FROM res.Reserva) OR Pagos<>(SELECT COUNT_BIG(*) FROM res.Pago)
    OR Habitaciones<>(SELECT COUNT_BIG(*) FROM hab.Habitacion)) THROW 51504,N'Cambió un conteo que debía conservarse.',1;
IF (SELECT COUNT(*) FROM fac.ProvinciaFiscal)<>7 OR (SELECT COUNT(*) FROM fac.CantonFiscal)<>84
    OR (SELECT COUNT(*) FROM fac.DistritoFiscal)<>494 THROW 51505,N'Catálogo territorial incompleto.',1;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(15,N'Datos fiscales versionados y facturación normal/electrónica simulada');
COMMIT TRANSACTION;
PRINT N'015 aplicada.';
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/016_Centro_Notificaciones.sql
-- =====================================================================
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
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/017_Entrega_Notificaciones_Cocina.sql
-- =====================================================================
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
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/018_Estados_Operativos.sql
-- =====================================================================
/* 018 — Estado operativo calculado, movimientos reales y ausencia confirmada.
   Preparación local: NO aplicar en Azure sin publicación coordinada y recuperación verificada.
   Requiere 017. sqlcmd -b -I -f 65001; una sola conexión. No cambia datos previos. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51800,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51801,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=18) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=17) THROW 51802,N'Aplique primero 017.',1;
IF dbo.fn_Param('HORA_CHECKIN') IS NULL OR dbo.fn_Param('HORA_CHECKIN') NOT BETWEEN 0 AND 23 OR dbo.fn_Param('HORA_CHECKOUT') IS NULL OR dbo.fn_Param('HORA_CHECKOUT') NOT BETWEEN 0 AND 23
 OR dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') IS NULL OR dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') NOT BETWEEN 0 AND 100 THROW 51804,N'Horarios o política de ausencia inválidos.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51803,N'Otra actualización está en curso.',1;
CREATE TABLE res.OperacionEstadia(
 IdOperacion BIGINT IDENTITY CONSTRAINT PK_OperacionEstadia PRIMARY KEY,
 IdReserva INT NOT NULL CONSTRAINT FK_OperacionEstadia_Reserva REFERENCES res.Reserva(IdReserva),
 Tipo VARCHAR(12) NOT NULL CONSTRAINT CK_OperacionEstadia_Tipo CHECK(Tipo IN('CHECKIN','CHECKOUT','NO_SHOW')),
 IdUsuario INT NOT NULL CONSTRAINT FK_OperacionEstadia_Usuario REFERENCES seg.Usuario(IdUsuario),
 FechaUtc DATETIME2(0) NOT NULL CONSTRAINT DF_OperacionEstadia_Fecha DEFAULT SYSUTCDATETIME(),
 Motivo NVARCHAR(500) NULL,IdFactura INT NULL CONSTRAINT FK_OperacionEstadia_Factura REFERENCES fac.Factura(IdFactura),
 PorcentajeRetencion DECIMAL(5,2) NULL,MontoRecibido DECIMAL(12,2) NULL,MontoRetenido DECIMAL(12,2) NULL,MaximoReembolsable DECIMAL(12,2) NULL,
 CONSTRAINT UQ_OperacionEstadia UNIQUE(IdReserva,Tipo),
 CONSTRAINT CK_OperacionEstadia_Ausencia CHECK(Tipo<>'NO_SHOW' OR (NULLIF(LTRIM(RTRIM(Motivo)),N'') IS NOT NULL
 AND PorcentajeRetencion BETWEEN 0 AND 100 AND MontoRecibido>=0 AND MontoRetenido>=0 AND MontoRetenido<=MontoRecibido AND MaximoReembolsable=MontoRecibido-MontoRetenido)));
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_OperacionEstadia_Inmutable ON res.OperacionEstadia AFTER UPDATE,DELETE AS
BEGIN THROW 50427,N'El historial de operaciones de estadía es inmutable.',1; END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER FUNCTION res.fn_EstadosOperativosReserva(@AhoraUtc DATETIME2(0)) RETURNS TABLE AS RETURN
 SELECT r.IdReserva,r.Estado EstadoReserva,
 CONVERT(VARCHAR(30),CASE
 WHEN r.Estado='NO_SHOW' THEN IIF(a.IdOperacion IS NULL,'NO_SHOW_LEGADO','NO_SHOW')
 WHEN r.Estado IN('CHECKOUT','CANCELADA','EXPIRADA') THEN r.Estado
 WHEN r.Estado='CHECKIN' THEN CASE WHEN t.AhoraLocal>t.SalidaLocal THEN 'SALIDA_ATRASADA' WHEN t.Hoy=r.FechaSalida THEN 'SALIDA_PENDIENTE' ELSE 'HOSPEDADO' END
 WHEN r.Estado='PENDIENTE' AND r.FechaExpiracion<SYSDATETIME() THEN 'BLOQUEO_VENCIDO'
 WHEN t.Hoy>=r.FechaSalida THEN 'PLAZO_ESTADIA_VENCIDO'
 WHEN t.Hoy<r.FechaEntrada THEN 'RESERVA_FUTURA'
 WHEN t.AhoraLocal>t.EntradaLocal THEN 'LLEGADA_ATRASADA' ELSE 'LLEGADA_PENDIENTE' END) Situacion,
 CONVERT(VARCHAR(30),CASE WHEN r.Estado='CANCELADA' AND d.Estado IN('PENDIENTE','FALLIDA') THEN 'REEMBOLSO_PENDIENTE'
 WHEN r.Estado='CANCELADA' AND d.Estado='RECHAZADA' THEN 'REVISION_FINANCIERA'
 WHEN r.Estado IN('CANCELADA','EXPIRADA') THEN 'SIN_COBRO_PENDIENTE'
 WHEN r.Estado='NO_SHOW' THEN CASE WHEN a.IdOperacion IS NULL THEN 'REVISION_AUSENCIA' WHEN r.MontoPagado>a.MontoRetenido THEN 'REEMBOLSO_PENDIENTE' ELSE 'SIN_COBRO_PENDIENTE' END
 WHEN r.Estado='CHECKOUT' AND f.Total IS NULL THEN 'REVISION_FINANCIERA'
 WHEN r.Estado='CHECKOUT' THEN CASE WHEN r.MontoPagado<f.Total THEN 'PAGO_PENDIENTE' WHEN r.MontoPagado>f.Total THEN 'REEMBOLSO_PENDIENTE' ELSE 'PAGO_COMPLETO' END
 WHEN r.MontoPagado<r.Total THEN 'PAGO_PENDIENTE' ELSE 'PAGO_COMPLETO' END) EstadoPago,
 CONVERT(DECIMAL(12,2),CASE WHEN r.Estado IN('CANCELADA','EXPIRADA','NO_SHOW') THEN 0
 WHEN r.Estado='CHECKOUT' THEN IIF(f.Total>r.MontoPagado,f.Total-r.MontoPagado,0)
 ELSE IIF(r.Total>r.MontoPagado,r.Total-r.MontoPagado,0) END) SaldoPorCobrar,
 CONVERT(DECIMAL(12,2),CASE WHEN r.Estado='CANCELADA' AND d.Estado IN('PENDIENTE','FALLIDA') THEN d.MaximoReembolsable
 WHEN r.Estado='NO_SHOW' AND a.IdOperacion IS NOT NULL THEN IIF(r.MontoPagado>a.MontoRetenido,r.MontoPagado-a.MontoRetenido,0)
 WHEN r.Estado='CHECKOUT' THEN IIF(r.MontoPagado>f.Total,r.MontoPagado-f.Total,0) ELSE 0 END) SaldoAFavor,
 DATEADD(HOUR,6,t.EntradaLocal) EntradaPrevistaUtc,DATEADD(HOUR,6,t.SalidaLocal) SalidaPrevistaUtc,
 ci.FechaUtc CheckInRealUtc,co.FechaUtc CheckOutRealUtc,a.FechaUtc NoShowRealUtc,
 CONVERT(BIT,IIF((r.Estado IN('CHECKIN','CHECKOUT') AND ci.IdOperacion IS NULL) OR (r.Estado='NO_SHOW' AND a.IdOperacion IS NULL),1,0)) HistorialLegado,
 CONVERT(BIT,IIF(r.Estado='CONFIRMADA' AND r.MontoPagado>=r.Total AND t.Hoy>=r.FechaEntrada AND t.Hoy<r.FechaSalida
 AND EXISTS(SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdReserva=r.IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=t.Hoy AND l.FechaHasta>t.Hoy)
 AND NOT EXISTS(SELECT 1 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion=l.IdHabitacion WHERE l.IdReserva=r.IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=t.Hoy AND l.FechaHasta>t.Hoy AND h.Estado<>'DISPONIBLE'),1,0)) PuedeCheckIn,
 CONVERT(BIT,IIF(r.Estado='CONFIRMADA' AND t.Hoy>r.FechaEntrada,1,0)) PuedeNoShow,
 CONVERT(DECIMAL(5,2),CASE WHEN a.IdOperacion IS NOT NULL THEN a.PorcentajeRetencion WHEN r.Estado IN('PENDIENTE','CONFIRMADA') THEN dbo.fn_Param('PCT_PENALIZACION_NO_SHOW') END) PorcentajeNoShow,
 CONVERT(DECIMAL(12,2),CASE WHEN a.IdOperacion IS NOT NULL THEN a.MontoRetenido WHEN r.Estado IN('PENDIENTE','CONFIRMADA') THEN ROUND(IIF(r.MontoPagado>0,r.MontoPagado,0)*dbo.fn_Param('PCT_PENALIZACION_NO_SHOW')/100,2) END) RetencionNoShow,
 @AhoraUtc ConsultaUtc
 FROM res.Reserva r
 CROSS APPLY(SELECT DATEADD(HOUR,-6,@AhoraUtc) AhoraLocal,CONVERT(DATE,DATEADD(HOUR,-6,@AhoraUtc)) Hoy,
 DATEADD(HOUR,CONVERT(INT,dbo.fn_Param('HORA_CHECKIN')),CONVERT(DATETIME2(0),r.FechaEntrada)) EntradaLocal,
 DATEADD(HOUR,CONVERT(INT,dbo.fn_Param('HORA_CHECKOUT')),CONVERT(DATETIME2(0),r.FechaSalida)) SalidaLocal)t
 LEFT JOIN res.OperacionEstadia ci ON ci.IdReserva=r.IdReserva AND ci.Tipo='CHECKIN'
 LEFT JOIN res.OperacionEstadia co ON co.IdReserva=r.IdReserva AND co.Tipo='CHECKOUT'
 LEFT JOIN res.OperacionEstadia a ON a.IdReserva=r.IdReserva AND a.Tipo='NO_SHOW'
 LEFT JOIN res.Cancelacion c ON c.IdReserva=r.IdReserva
 LEFT JOIN res.DevolucionCancelacion d ON d.IdCancelacion=c.IdCancelacion
 OUTER APPLY(SELECT TOP(1) fa.Total FROM fac.Factura fa WHERE fa.IdReserva=r.IdReserva AND fa.TipoDocumento<>'NC' AND fa.Estado<>'ANULADA' ORDER BY fa.IdFactura DESC)f;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER VIEW res.vEstadosOperativosReserva AS SELECT * FROM res.fn_EstadosOperativosReserva(SYSUTCDATETIME());
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckIn @IdReserva INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Salida DATE,@Total DECIMAL(12,2),@Pagado DECIMAL(12,2),
 @Hoy DATE=CONVERT(DATE,dbo.fn_AhoraCostaRica());
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Salida=FechaSalida,@Total=Total,@Pagado=MontoPagado FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado IS NULL THROW 50030,N'La reservación no existe.',1;
  IF @Estado='CHECKIN' AND EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='CHECKIN')
  BEGIN COMMIT; RETURN; END;
  IF @Estado<>'CONFIRMADA' THROW 50040,N'Solo se hace check-in de reservaciones confirmadas.',1;
  IF @Total>@Pagado
  BEGIN
   DECLARE @msg NVARCHAR(2048)=CONCAT(N'No es posible realizar el check-in. La reservación tiene un saldo pendiente de ₡',FORMAT(@Total-@Pagado,N'N2',N'es-CR'),N'.');
   THROW 50043,@msg,1;
  END;
  IF @Hoy<@Entrada OR @Hoy>=@Salida THROW 50041,N'El check-in solo puede hacerse dentro de las fechas reservadas.',1;
  IF NOT EXISTS(SELECT 1 FROM res.ReservaHabitacion WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaDesde<=@Hoy AND FechaHasta>@Hoy)
   THROW 50420,N'La reservación no tiene habitaciones activas para este día.',1;
  IF EXISTS(SELECT 1 FROM res.ReservaHabitacion l JOIN hab.Habitacion h WITH(UPDLOCK,HOLDLOCK) ON h.IdHabitacion=l.IdHabitacion
  WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=@Hoy AND l.FechaHasta>@Hoy AND h.Estado<>'DISPONIBLE')
   THROW 50042,N'Alguna habitación asignada no está lista. Asigne otra con el cambio de habitación.',1;
  UPDATE res.Reserva SET Estado='CHECKIN',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
  UPDATE h SET Estado='OCUPADA' FROM hab.Habitacion h JOIN res.ReservaHabitacion l ON l.IdHabitacion=h.IdHabitacion
   WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA' AND l.FechaDesde<=@Hoy AND l.FechaHasta>@Hoy;
  INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario) VALUES(@IdReserva,'CHECKIN',@IdUsuario);
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 SELECT l.IdReservaHabitacion,h.Codigo,l.Adultos+l.Ninos Personas FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion=l.IdHabitacion WHERE l.IdReserva=@IdReserva AND l.Estado='ACTIVA';
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckOut @IdReserva INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Salida DATE,@Corte DATE,@Cliente INT,@Factura INT,@Hoy DATE=CONVERT(DATE,dbo.fn_AhoraCostaRica());
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Salida=FechaSalida,@Cliente=IdCliente FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado='CHECKOUT' SELECT @Factura=IdFactura FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='CHECKOUT';
  IF @Factura IS NULL
  BEGIN
   IF @Estado IS NULL OR @Estado<>'CHECKIN' THROW 50050,N'Solo se hace check-out de una reservación con check-in.',1;
   IF EXISTS(SELECT 1 FROM coc.Pedido p JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=p.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND p.Estado NOT IN('ENTREGADO','CANCELADO'))
    THROW 50051,N'Hay pedidos de servicio a la habitación sin entregar.',1;
   SET @Corte=IIF(@Hoy<@Salida,@Hoy,@Salida);
   IF @Corte<=@Entrada SET @Corte=DATEADD(DAY,1,@Entrada);
   IF @Corte<@Salida
   BEGIN
    UPDATE res.ReservaHabitacion SET Estado='CANCELADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaDesde>=@Corte;
    UPDATE res.ReservaHabitacion SET FechaHasta=@Corte WHERE IdReserva=@IdReserva AND Estado='ACTIVA' AND FechaHasta>@Corte;
    UPDATE res.Reserva SET FechaSalida=@Corte WHERE IdReserva=@IdReserva;
   END;
   UPDATE res.ReservaHabitacion SET Estado='FINALIZADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
   EXEC res.sp_RecalcularReserva @IdReserva;
   EXEC fac.sp_GenerarFacturaEstadia @IdReserva,@IdUsuario,@Factura OUTPUT;
   UPDATE res.Reserva SET Estado='CHECKOUT',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
   UPDATE h SET Estado='LIMPIEZA' FROM hab.Habitacion h WHERE h.Estado='OCUPADA'
   AND EXISTS(SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdReserva=@IdReserva AND l.IdHabitacion=h.IdHabitacion AND l.Estado='FINALIZADA');
   UPDATE t SET Estado='EXPIRADA',FechaRevocacion=SYSDATETIME() FROM hab.TarjetaHabitacion t JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=t.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND t.Estado='ACTIVA';
   UPDATE res.Cliente SET EstadiasCompletadas=EstadiasCompletadas+1,EsFrecuente=IIF(EstadiasCompletadas+1>=dbo.fn_Param('ESTADIAS_CLIENTE_FRECUENTE'),1,EsFrecuente) WHERE IdCliente=@Cliente;
   INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,IdFactura) VALUES(@IdReserva,'CHECKOUT',@IdUsuario,@Factura);
  END;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 SELECT f.IdFactura,f.TipoDocumento,f.Consecutivo,f.Clave,f.Subtotal,f.Descuento,f.Impuesto,f.Total,f.Estado,r.MontoPagado,
 IIF(f.Total>r.MontoPagado,f.Total-r.MontoPagado,0) SaldoPorCobrar,IIF(r.MontoPagado>f.Total,r.MontoPagado-f.Total,0) SaldoAFavorCliente
 FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva=f.IdReserva WHERE f.IdFactura=@Factura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_RegistrarNoShow @IdReserva INT,@IdUsuario INT,@Motivo NVARCHAR(500),@MontoPagadoEsperado DECIMAL(12,2)=NULL,@PorcentajeEsperado DECIMAL(5,2)=NULL AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','A';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 IF ISNULL(LEN(LTRIM(RTRIM(@Motivo))),0)<10 THROW 50421,N'Indique el motivo y la comprobación de la ausencia (al menos 10 caracteres).',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Neto DECIMAL(12,2),@Pct DECIMAL(5,2)=dbo.fn_Param('PCT_PENALIZACION_NO_SHOW'),@Retenido DECIMAL(12,2),@Factura INT,@Desc VARCHAR(200);
 IF @Pct IS NULL OR @Pct NOT BETWEEN 0 AND 100 THROW 50421,N'El porcentaje de no-show configurado es inválido.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Neto=MontoPagado FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado IS NULL THROW 50030,N'La reservación no existe.',1;
  IF @Estado='NO_SHOW' AND EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW')
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW' AND IdUsuario=@IdUsuario AND Motivo=LTRIM(RTRIM(@Motivo)))
    THROW 50423,N'La ausencia ya fue confirmada. Se conserva su motivo y responsable original.',1;
   COMMIT; RETURN;
  END;
  IF @Estado<>'CONFIRMADA' THROW 50422,N'Solo se registra ausencia de una reserva confirmada sin check-in.',1;
  IF CONVERT(DATE,dbo.fn_AhoraCostaRica())<=@Entrada THROW 50422,N'La ausencia solo puede confirmarse a partir del día siguiente a la llegada prevista, en horario de Costa Rica.',1;
  IF @MontoPagadoEsperado IS NULL OR @PorcentajeEsperado IS NULL OR @MontoPagadoEsperado<>@Neto OR @PorcentajeEsperado<>@Pct
   THROW 50425,N'Cambiaron los pagos o la retención desde la revisión. Actualice el resumen antes de confirmar la ausencia.',1;
  SET @Neto=IIF(@Neto>0,@Neto,0); SET @Retenido=ROUND(@Neto*@Pct/100,2);
  UPDATE res.ReservaHabitacion SET Estado='CANCELADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
  UPDATE res.Abono SET Estado='ANULADO' WHERE IdReserva=@IdReserva AND Estado IN('PENDIENTE','VENCIDO');
  UPDATE res.Reserva SET Estado='NO_SHOW',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
  IF @Retenido>0
  BEGIN
   SET @Desc=CONCAT('Penalización por no presentarse (',@Pct,'% de lo pagado neto)');
   EXEC fac.sp_FacturarPenalizacion @IdReserva,@Retenido,@Desc,@IdUsuario,@Factura OUTPUT;
  END;
  INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,Motivo,IdFactura,PorcentajeRetencion,MontoRecibido,MontoRetenido,MaximoReembolsable)
   VALUES(@IdReserva,'NO_SHOW',@IdUsuario,LTRIM(RTRIM(@Motivo)),@Factura,@Pct,@Neto,@Retenido,@Neto-@Retenido);
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Pago_AusenciaRetencion ON res.Pago AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM(SELECT IdReserva FROM inserted UNION SELECT IdReserva FROM deleted) x
 JOIN res.OperacionEstadia o ON o.IdReserva=x.IdReserva AND o.Tipo='NO_SHOW'
 CROSS APPLY(SELECT ISNULL(SUM(CASE WHEN Anulado=1 THEN 0 WHEN TipoMovimiento='REEMBOLSO' THEN -Monto ELSE Monto END),0) Neto FROM res.Pago WHERE IdReserva=x.IdReserva)p
 WHERE p.Neto<o.MontoRetenido) THROW 50424,N'El movimiento excede el reembolso disponible o reduce la retención registrada de la ausencia.',1;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_MantenimientoReservas @Silencioso BIT=0 AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 DECLARE @Af TABLE(IdReserva INT PRIMARY KEY,NuevoEstado VARCHAR(12) COLLATE DATABASE_DEFAULT);
 DECLARE @Venc TABLE(IdAbono INT PRIMARY KEY);
 DECLARE @tc INT=@@TRANCOUNT;
 BEGIN TRY
  IF @tc=0 BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  UPDATE res.Reserva SET Estado='EXPIRADA',FechaModificacion=SYSDATETIME() OUTPUT inserted.IdReserva,inserted.Estado INTO @Af WHERE Estado='PENDIENTE' AND FechaExpiracion<SYSDATETIME();
  UPDATE l SET Estado='CANCELADA' FROM res.ReservaHabitacion l JOIN @Af a ON a.IdReserva=l.IdReserva WHERE l.Estado='ACTIVA';
  UPDATE ab SET Estado='ANULADO' FROM res.Abono ab JOIN @Af a ON a.IdReserva=ab.IdReserva WHERE ab.Estado IN('PENDIENTE','VENCIDO');
  -- Una lectura de disponibilidad ya no confirma ausencias ni emite penalizaciones históricas.
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Reserva ',r.CodigoReserva,N' expirada'),N'Su reservación expiró porque no se recibió el anticipo a tiempo. Las habitaciones fueron liberadas.',
   'RESERVA_EXPIRADA',r.IdReserva FROM @Af a JOIN res.Reserva r ON r.IdReserva=a.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  UPDATE ab SET Estado='VENCIDO' OUTPUT inserted.IdAbono INTO @Venc FROM res.Abono ab JOIN res.Reserva r ON r.IdReserva=ab.IdReserva
   WHERE ab.Estado='PENDIENTE' AND ab.FechaLimite<SYSDATETIME() AND r.Estado IN('CONFIRMADA','CHECKIN');
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Abono vencido de la reserva ',r.CodigoReserva),
   CONCAT(N'El abono #',ab.Numero,N' por ',FORMAT(ab.SaldoPendiente,'N2'),N' venció el ',FORMAT(ab.FechaLimite,'dd/MM/yyyy HH:mm'),N'. Saldo total pendiente: ',FORMAT(r.SaldoTotal,'N2'),N'.'),
   'ABONO_VENCIDO',ab.IdAbono FROM @Venc v JOIN res.Abono ab ON ab.IdAbono=v.IdAbono JOIN res.Reserva r ON r.IdReserva=ab.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  IF @tc=0 COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 IF @Silencioso=0 SELECT NuevoEstado,COUNT(*) Cantidad FROM @Af GROUP BY NuevoEstado;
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
 UPDATE n SET FechaProgramadaUtc=DATEADD(SECOND,1,DATEADD(HOUR,6+@hora,CONVERT(DATETIME2(0),r.FechaEntrada)))
 FROM adm.Notificacion n JOIN res.Reserva r ON r.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.Tipo='LLEGADA_ATRASADA' AND n.FechaCancelacionUtc IS NULL
 AND n.FechaProgramadaUtc>@ahora AND r.Estado IN('PENDIENTE','CONFIRMADA')
 AND n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA')
 AND n.FechaProgramadaUtc<>DATEADD(SECOND,1,DATEADD(HOUR,6+@hora,CONVERT(DATETIME2(0),r.FechaEntrada)));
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
 N'Recepción','recepcion','RECEPCION',DATEADD(SECOND,IIF(v.Tipo='LLEGADA_ATRASADA',1,0),DATEADD(HOUR,6+v.Hora,CONVERT(DATETIME2(0),r.FechaEntrada))),'LLEGADA',r.IdReserva
 FROM res.Reserva r CROSS APPLY(VALUES('LLEGADA','MEDIA',N'Llegada prevista',0),('LLEGADA_ATRASADA','IMPORTANTE',N'Llegada pendiente después de la hora prevista',@hora))v(Tipo,Prioridad,Titulo,Hora)
 WHERE r.Estado IN('PENDIENTE','CONFIRMADA') AND r.FechaEntrada>=CONVERT(DATE,DATEADD(HOUR,-6,@ahora)) AND r.FechaEntrada<=DATEADD(DAY,30,CONVERT(DATE,DATEADD(HOUR,-6,@ahora)))
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':',v.Tipo));
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA'),'LLEGADA_ATRASADA','IMPORTANTE',
 N'Revisar llegada pendiente de fecha anterior',CONCAT(r.CodigoReserva,N' · Llegada prevista ',CONVERT(CHAR(10),r.FechaEntrada,120),N'. Ausencia no confirmada; requiere revisión de Recepción.'),
 N'Recepción','recepcion','RECEPCION','LLEGADA',r.IdReserva
 FROM res.Reserva r WHERE r.Estado IN('CONFIRMADA','PENDIENTE') AND r.FechaEntrada<CONVERT(DATE,DATEADD(HOUR,-6,@ahora))
 AND (r.Estado='CONFIRMADA' OR r.FechaExpiracion IS NULL OR r.FechaExpiracion>=SYSDATETIME())
 AND NOT EXISTS(SELECT 1 FROM adm.Notificacion n WHERE n.ClaveEvento=CONCAT('LLEGADA:',r.IdReserva,':',CONVERT(CHAR(8),r.FechaEntrada,112),':LLEGADA_ATRASADA'));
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
 ISNULL(CHECKSUM_AGG(BINARY_CHECKSUM(IdNotificacion,FechaLecturaUtc,FechaCancelacionUtc,FechaProgramadaUtc)),0) Huella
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
CREATE OR ALTER PROCEDURE adm.sp_EstadoEntregaNotificaciones @IdUsuario INT AS
BEGIN
 SET NOCOUNT ON;
 IF EXISTS(SELECT 1 FROM seg.Usuario WHERE IdUsuario=@IdUsuario AND DebeCambiarPassword=1)
 THROW 50100,N'Complete el cambio de contraseña antes de recibir avisos.',1;
 EXEC adm.sp_ResumenNotificaciones @IdUsuario;
 -- Solo una huella, sin datos de pedidos ajenos. Cambiar lectura no cambia la lista de pendientes de Cocina.
 SELECT
 (SELECT CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',ISNULL(STRING_AGG(CONVERT(VARCHAR(MAX),CONCAT(p.IdPedido,':',CONVERT(VARCHAR(18),p.RowVer,1))),';') WITHIN GROUP(ORDER BY p.IdPedido),'')),2)
 FROM coc.Pedido p WHERE p.Estado NOT IN('ENTREGADO','CANCELADO') AND (seg.fn_TienePermiso(@IdUsuario,'COCINA','V')=1 OR seg.fn_TienePermiso(@IdUsuario,'SERVICIO_HABITACION','V')=1)) RevisionCocina,
 (SELECT CONVERT(VARCHAR(64),HASHBYTES('SHA2_256',ISNULL(STRING_AGG(CONVERT(VARCHAR(MAX),CONCAT(r.IdReserva,':',CONVERT(VARCHAR(18),r.RowVer,1))),';') WITHIN GROUP(ORDER BY r.IdReserva),'')),2)
 FROM res.Reserva r WHERE seg.fn_TienePermiso(@IdUsuario,'RECEPCION','V')=1 OR seg.fn_TienePermiso(@IdUsuario,'RESERVAS','V')=1) RevisionRecepcion;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO

-- La API no recibe SELECT directo de VersionEsquema. Solo se expone un conteo acotado,
-- sin SQL dinámico ni datos operativos; permite verificar salud con mínimo privilegio.
CREATE OR ALTER PROCEDURE res.sp_VerificarEsquemaAplicacion @VersionRequerida INT
WITH EXECUTE AS OWNER
AS
BEGIN
 SET NOCOUNT ON;
 IF @VersionRequerida IS NULL OR @VersionRequerida<11 OR @VersionRequerida>999999
  THROW 51820,N'Contrato de esquema inválido.',1;
 SELECT COUNT(*) AS [Value] FROM dbo.VersionEsquema WHERE Version BETWEEN 1 AND @VersionRequerida;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
 DENY INSERT,UPDATE,DELETE ON res.OperacionEstadia TO rol_api;
 GRANT SELECT ON res.vEstadosOperativosReserva TO rol_api;
 GRANT EXECUTE ON res.sp_RegistrarNoShow TO rol_api;
 GRANT EXECUTE ON res.sp_VerificarEsquemaAplicacion TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(18,N'Estados operativos y movimientos reales de estadía');
COMMIT;
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/019_Llave_Digital_Vehiculos.sql
-- =====================================================================
/* 019 — App de huéspedes: llave digital del titular y vehículo pre-registrado.
   Requiere 018. sqlcmd -b -I -f 65001; una sola conexión. No cambia datos previos.
   - La llave digital es una fila más de hab.TarjetaHabitacion con código 'APP-...': la cerradura
     la valida con el mismo hab.sp_ValidarAcceso y Recepción la ve y revoca como cualquier tarjeta.
     Hay a lo sumo una llave de app activa por habitación y no cuenta en el límite de tarjetas físicas.
   - hab.VehiculoReserva guarda la placa que el titular anuncia desde la app. No ocupa espacio:
     el encargado sigue registrando la entrada real con hab.sp_RegistrarEntradaParqueo. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 51900,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 51901,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=19) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=18) THROW 51902,N'Aplique primero 018.',1;
IF OBJECT_ID('hab.TarjetaHabitacion','U') IS NULL OR OBJECT_ID('hab.EstanciaParqueo','U') IS NULL
   OR OBJECT_ID('hab.fn_NormalizarPlaca','FN') IS NULL OR OBJECT_ID('dbo.fn_AhoraCostaRica','FN') IS NULL
    THROW 51904,N'Faltan objetos de 012 o anteriores.',1;
IF EXISTS(SELECT 1 FROM hab.TarjetaHabitacion WHERE CodigoTarjeta LIKE 'APP-%')
    THROW 51905,N'Ya existen tarjetas con prefijo APP-: revise antes de continuar.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 51903,N'Otra actualización está en curso.',1;
CREATE TABLE hab.VehiculoReserva(
    IdVehiculo    INT IDENTITY(1,1) CONSTRAINT PK_VehiculoReserva PRIMARY KEY,
    IdReserva     INT NOT NULL CONSTRAINT FK_VehiculoReserva_Reserva REFERENCES res.Reserva(IdReserva),
    Placa         VARCHAR(10) COLLATE Modern_Spanish_CI_AS NOT NULL,
    TipoVehiculo  VARCHAR(12) COLLATE Modern_Spanish_CI_AS NOT NULL CONSTRAINT CK_VehiculoReserva_Tipo
                  CHECK (TipoVehiculo IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')),
    Descripcion   VARCHAR(60) COLLATE Modern_Spanish_CI_AS NULL,      -- marca, modelo o color
    RegistradoPor INT NOT NULL CONSTRAINT FK_VehiculoReserva_Usuario REFERENCES seg.Usuario(IdUsuario),
    FechaRegistro DATETIME2(0) NOT NULL CONSTRAINT DF_VehiculoReserva_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_VehiculoReserva_Placa UNIQUE (IdReserva, Placa),
    CONSTRAINT CK_VehiculoReserva_Placa CHECK (LEN(Placa) >= 2 AND Placa NOT LIKE '%[^A-Z0-9]%'));
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Tarjetas físicas: una por huésped. Llave de la app: una por habitación, aparte de las físicas
CREATE OR ALTER TRIGGER hab.trg_Tarjeta_Validar ON hab.TarjetaHabitacion AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(TokenQRHash) OR UPDATE(IdHabitacion) OR UPDATE(CodigoTarjeta))
        THROW 50043, N'Los datos de una tarjeta emitida no se modifican: revóquela y emita otra.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdTarjeta = i.IdTarjeta WHERE d.Estado <> 'ACTIVA' AND i.Estado = 'ACTIVA')
        THROW 50044, N'Una tarjeta revocada o expirada no puede reactivarse.', 1;
    IF EXISTS (SELECT 1 FROM inserted i
               JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = i.IdReservaHabitacion
               JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
               WHERE i.Estado = 'ACTIVA' AND (lin.IdHabitacion <> i.IdHabitacion OR lin.Estado <> 'ACTIVA' OR r.Estado <> 'CHECKIN'))
        THROW 50045, N'Solo se emiten tarjetas para habitaciones con check-in activo.', 1;
    IF EXISTS (SELECT 1 FROM res.ReservaHabitacion lin
               WHERE lin.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND (SELECT COUNT(*) FROM hab.TarjetaHabitacion t
                      WHERE t.IdReservaHabitacion = lin.IdReservaHabitacion AND t.Estado = 'ACTIVA'
                        AND t.CodigoTarjeta NOT LIKE 'APP-%') > lin.Adultos + lin.Ninos)
        THROW 50046, N'Ya existe una tarjeta activa por cada huésped de la habitación.', 1;
    IF EXISTS (SELECT 1 FROM hab.TarjetaHabitacion t
               WHERE t.IdReservaHabitacion IN (SELECT IdReservaHabitacion FROM inserted)
                 AND t.Estado = 'ACTIVA' AND t.CodigoTarjeta LIKE 'APP-%'
               GROUP BY t.IdReservaHabitacion HAVING COUNT(*) > 1)
        THROW 50440, N'Ya hay una llave digital activa para esa habitación.', 1;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Llave digital: solo el titular, con check-in activo y para una habitación de su estadía de hoy.
   El backend genera el token y envía solo su SHA-256 (como hab.sp_EmitirTarjeta). Emitir otra
   revoca la anterior: así el titular la pasa a un teléfono nuevo y la del viejo deja de abrir. */
CREATE OR ALTER PROCEDURE hab.sp_EmitirLlaveCliente
    @IdReservaHabitacion INT, @TokenQRHash BINARY(32), @CodigoTarjeta VARCHAR(20), @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT, @Estado VARCHAR(12), @EstadoLinea VARCHAR(10), @Desde DATE, @Hasta DATE, @IdTarjeta INT,
            @Hoy DATE = CONVERT(DATE, dbo.fn_AhoraCostaRica());
    IF @CodigoTarjeta IS NULL OR @CodigoTarjeta NOT LIKE 'APP-%' OR @TokenQRHash IS NULL
        THROW 50441, N'Datos de llave digital inválidos.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Cliente = r.IdCliente, @Estado = r.Estado, @EstadoLinea = lin.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta
        FROM res.ReservaHabitacion lin WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
        IF @Cliente IS NULL OR @Cliente <> @IdUsuario THROW 50020, N'La línea de reservación no existe.', 1;
        IF @Estado <> 'CHECKIN' THROW 50442, N'La llave digital se activa después del check-in en Recepción.', 1;
        IF @EstadoLinea <> 'ACTIVA' OR @Hoy < @Desde OR @Hoy >= @Hasta
            THROW 50443, N'Esa habitación no corresponde a su estadía de hoy.', 1;
        UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
        WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA' AND CodigoTarjeta LIKE 'APP-%';
        INSERT hab.TarjetaHabitacion(IdReservaHabitacion, IdHabitacion, CodigoTarjeta, TokenQRHash, ValidaDesde, ValidaHasta, EmitidaPor)
        SELECT lin.IdReservaHabitacion, lin.IdHabitacion, @CodigoTarjeta, @TokenQRHash, SYSDATETIME(),
               DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKOUT') AS INT), CAST(lin.FechaHasta AS DATETIME2(0))), @IdUsuario
        FROM res.ReservaHabitacion lin WHERE lin.IdReservaHabitacion = @IdReservaHabitacion;
        SET @IdTarjeta = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT @IdTarjeta AS IdTarjeta;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- El titular desactiva su llave (por ejemplo, perdió el teléfono y entró desde otro)
CREATE OR ALTER PROCEDURE hab.sp_RevocarLlaveCliente @IdTarjeta INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    UPDATE t SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
    FROM hab.TarjetaHabitacion t
    JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
    JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
    WHERE t.IdTarjeta = @IdTarjeta AND t.CodigoTarjeta LIKE 'APP-%' AND r.IdCliente = @IdUsuario AND t.Estado = 'ACTIVA';
    IF @@ROWCOUNT = 0
    BEGIN
        IF EXISTS (SELECT 1 FROM hab.TarjetaHabitacion t
                   JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = t.IdReservaHabitacion
                   JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
                   WHERE t.IdTarjeta = @IdTarjeta AND t.CodigoTarjeta LIKE 'APP-%' AND r.IdCliente = @IdUsuario)
            THROW 50444, N'La llave digital ya no está activa.', 1;
        THROW 50445, N'La llave digital no existe.', 1;
    END
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Vehículo anunciado por el titular: uno por habitación de la reservación y solo mientras está vigente.
   La placa se normaliza igual que en la entrada real al parqueo */
CREATE OR ALTER PROCEDURE hab.sp_RegistrarVehiculoReserva
    @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12), @Descripcion VARCHAR(60) = NULL,
    @IdUsuario INT, @IdVehiculo INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Cliente INT, @Estado VARCHAR(12), @Habitaciones INT;
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    SET @Descripcion = NULLIF(LTRIM(RTRIM(@Descripcion)), '');
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF @TipoVehiculo IS NULL OR @TipoVehiculo NOT IN ('AUTOMOVIL','MOTOCICLETA','MICROBUS','PICKUP','OTRO')
        THROW 50446, N'Tipo de vehículo no válido.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Cliente = IdCliente, @Estado = Estado FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF @Cliente IS NULL OR @Cliente <> @IdUsuario THROW 50030, N'La reservación no existe.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN')
            THROW 50447, N'Solo puede registrar vehículos en reservaciones vigentes.', 1;
        IF EXISTS (SELECT 1 FROM hab.VehiculoReserva WHERE IdReserva = @IdReserva AND Placa = @Placa)
            THROW 50448, N'Ese vehículo ya está registrado en la reservación.', 1;
        SELECT @Habitaciones = COUNT(*) FROM res.ReservaHabitacion WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        IF (SELECT COUNT(*) FROM hab.VehiculoReserva WHERE IdReserva = @IdReserva) >= IIF(@Habitaciones < 1, 1, @Habitaciones)
            THROW 50449, N'Puede registrar un vehículo por habitación reservada.', 1;
        INSERT hab.VehiculoReserva(IdReserva, Placa, TipoVehiculo, Descripcion, RegistradoPor)
        VALUES (@IdReserva, @Placa, @TipoVehiculo, @Descripcion, @IdUsuario);
        SET @IdVehiculo = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Quitarlo: no mientras el vehículo esté dentro (su salida la registra el personal de parqueo)
CREATE OR ALTER PROCEDURE hab.sp_EliminarVehiculoReserva @IdVehiculo INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @Placa VARCHAR(10);
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdReserva = v.IdReserva, @Placa = v.Placa
        FROM hab.VehiculoReserva v WITH (UPDLOCK, HOLDLOCK)
        JOIN res.Reserva r ON r.IdReserva = v.IdReserva
        WHERE v.IdVehiculo = @IdVehiculo AND r.IdCliente = @IdUsuario;
        IF @IdReserva IS NULL THROW 50205, N'El registro de parqueo no existe.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WHERE IdReserva = @IdReserva AND Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'El vehículo está dentro del parqueo: su salida la registra el personal.', 1;
        DELETE hab.VehiculoReserva WHERE IdVehiculo = @IdVehiculo;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Vehículos de una reservación del titular, con su espacio si ya entró
CREATE OR ALTER PROCEDURE hab.sp_ListarVehiculosReserva @IdReserva INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND IdCliente = @IdUsuario)
        THROW 50030, N'La reservación no existe.', 1;
    SELECT v.IdVehiculo, v.Placa, v.TipoVehiculo, v.Descripcion, v.FechaRegistro,
           e.Codigo AS Espacio, e.Zona, ep.FechaEntrada
    FROM hab.VehiculoReserva v
    OUTER APPLY (SELECT TOP (1) x.IdEspacio, x.FechaEntrada FROM hab.EstanciaParqueo x
                 WHERE x.IdReserva = v.IdReserva AND x.Placa = v.Placa AND x.FechaSalida IS NULL) ep
    LEFT JOIN hab.EspacioParqueo e ON e.IdEspacio = ep.IdEspacio
    WHERE v.IdReserva = @IdReserva
    ORDER BY v.IdVehiculo;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Para el formulario de entrada: muestra los vehículos anunciados y también busca por esa placa
CREATE OR ALTER PROCEDURE hab.sp_BuscarReservasParqueo @IdUsuario INT, @Texto VARCHAR(60) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'V';
    SET @Texto = NULLIF(LTRIM(RTRIM(@Texto)), '');
    DECLARE @PlacaTexto VARCHAR(20) = hab.fn_NormalizarPlaca(@Texto);
    SELECT TOP (30) r.IdReserva, r.CodigoReserva, r.Estado, r.FechaEntrada, r.FechaSalida,
           CONCAT(pe.Nombre, ' ', pe.Apellidos) AS Huesped, hb.Habitaciones,
           (SELECT COUNT(*) FROM hab.EstanciaParqueo x WHERE x.IdReserva = r.IdReserva AND x.FechaSalida IS NULL) AS VehiculosDentro,
           vr.Vehiculos AS VehiculosAnunciados
    FROM res.Reserva r
    JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
    OUTER APPLY (SELECT STRING_AGG(h.Codigo, ', ') WITHIN GROUP (ORDER BY h.Codigo) AS Habitaciones
                 FROM res.ReservaHabitacion l JOIN hab.Habitacion h ON h.IdHabitacion = l.IdHabitacion
                 WHERE l.IdReserva = r.IdReserva AND l.Estado = 'ACTIVA') hb
    OUTER APPLY (SELECT STRING_AGG(CONCAT(v.Placa, ' ', v.TipoVehiculo, IIF(v.Descripcion IS NULL, '', CONCAT(' (', v.Descripcion, ')'))), ', ')
                        WITHIN GROUP (ORDER BY v.IdVehiculo) AS Vehiculos
                 FROM hab.VehiculoReserva v WHERE v.IdReserva = r.IdReserva) vr
    WHERE r.Estado IN ('CONFIRMADA','CHECKIN')
      AND (@Texto IS NULL OR r.CodigoReserva LIKE CONCAT('%', @Texto, '%')
           OR CONCAT(pe.Nombre, ' ', pe.Apellidos) LIKE CONCAT('%', @Texto, '%')
           OR hb.Habitaciones LIKE CONCAT('%', @Texto, '%')
           OR (LEN(@PlacaTexto) >= 2 AND EXISTS (SELECT 1 FROM hab.VehiculoReserva v
                                                 WHERE v.IdReserva = r.IdReserva AND v.Placa LIKE CONCAT('%', @PlacaTexto, '%'))))
    ORDER BY IIF(r.Estado = 'CHECKIN', 0, 1), r.FechaEntrada, r.IdReserva;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    -- Escrituras solo por los procedimientos; la lectura ya la da el SELECT sobre el esquema hab
    DENY INSERT, UPDATE, DELETE ON hab.VehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_EmitirLlaveCliente TO rol_api;
    GRANT EXECUTE ON hab.sp_RevocarLlaveCliente TO rol_api;
    GRANT EXECUTE ON hab.sp_RegistrarVehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_EliminarVehiculoReserva TO rol_api;
    GRANT EXECUTE ON hab.sp_ListarVehiculosReserva TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(19,N'Llave digital del titular y vehículo pre-registrado');
COMMIT;
GO
SET NOEXEC OFF;
GO
GO

-- =====================================================================
-- Origen: BaseDatos/Migraciones/020_Correcciones_Pruebas_Integrales.sql
-- =====================================================================
/* 020 — Correcciones de las pruebas integrales del 2026-12-13.
   Requiere 019. sqlcmd -b -I -f 65001; una sola conexión. Transaccional e idempotente (si existe la 20 no hace nada).
   Solo redefine procedimientos/triggers, amplía dos CHECK de tipos de correo (y el de tipos de línea de factura
   en el esquema heredado de producción) y agrega el puesto "Jefe General" en instalaciones nuevas. No modifica reservaciones, pagos, facturas, usuarios ni salarios. Detalle en README_020.md. */
SET NOCOUNT ON; SET XACT_ABORT ON;
SET ANSI_NULLS ON; SET QUOTED_IDENTIFIER ON; SET ANSI_WARNINGS ON; SET ANSI_PADDING ON;
SET ARITHABORT ON; SET CONCAT_NULL_YIELDS_NULL ON; SET NUMERIC_ROUNDABORT OFF;
GO
IF DB_NAME()<>N'HotelDB' THROW 52000,N'Base no reconocida.',1;
IF OBJECT_ID('dbo.VersionEsquema','U') IS NULL THROW 52001,N'Falta historial de versiones.',1;
IF EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=20) SET NOEXEC ON;
GO
IF NOT EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=19) THROW 52002,N'Aplique primero 019.',1;
BEGIN TRANSACTION;
DECLARE @lock INT;
EXEC @lock=sys.sp_getapplock @Resource=N'HotelDB.Actualizaciones',@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=10000;
IF @lock<0 THROW 52003,N'Otra actualización está en curso.',1;
-- Tipos de correo nuevos: aviso de no-show y respuesta de Hacienda (simulada)
ALTER TABLE dbo.ColaCorreo DROP CONSTRAINT CK_ColaCorreo_Tipo;
ALTER TABLE dbo.ColaCorreo WITH CHECK ADD CONSTRAINT CK_ColaCorreo_Tipo CHECK (Tipo IN ('RECUPERAR_PASSWORD','ABONO_VENCIDO',
    'FACTURA_ANULADA','FACTURA_EMITIDA','CAMBIO_RESERVA','RESERVA_EXPIRADA','RESERVA_CANCELADA','RESERVA_CONFIRMADA','RESERVA_CREADA',
    'RESERVA_NO_SHOW','FACTURA_HACIENDA'));
ALTER TABLE adm.PreferenciaNotificacion DROP CONSTRAINT CK_PreferenciaNotificacion_Tipo;
ALTER TABLE adm.PreferenciaNotificacion WITH CHECK ADD CONSTRAINT CK_PreferenciaNotificacion_Tipo CHECK (Tipo IN ('ABONO_VENCIDO',
    'CAMBIO_RESERVA','RESERVA_EXPIRADA','RESERVA_CANCELADA','RESERVA_CONFIRMADA','RESERVA_CREADA','RESERVA_NO_SHOW'));
-- Esquema heredado (011 conservó su CHECK anterior): sin CARGO_SERVICIO, el check-out con pedidos no se podía facturar.
-- Solo se amplía la lista; las líneas existentes ya cumplen
IF NOT EXISTS (SELECT 1 FROM sys.check_constraints WHERE parent_object_id = OBJECT_ID('fac.FacturaDetalle')
               AND name = 'CK_FD_Tipo' AND definition LIKE '%CARGO_SERVICIO%')
BEGIN
    IF OBJECT_ID('fac.CK_FD_Tipo', 'C') IS NOT NULL ALTER TABLE fac.FacturaDetalle DROP CONSTRAINT CK_FD_Tipo;
    ALTER TABLE fac.FacturaDetalle WITH CHECK ADD CONSTRAINT CK_FD_Tipo
        CHECK (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA','SERVICIO_HABITACION','CARGO_SERVICIO','PENALIZACION'));
END
-- El mesero registra pedidos (comida y bebida) desde su tablero: SERVICIO_HABITACION:C
UPDATE rm SET PuedeCrear = 1
FROM seg.RolModulo rm JOIN seg.Rol r ON r.IdRol = rm.IdRol JOIN seg.Modulo m ON m.IdModulo = rm.IdModulo
WHERE r.Codigo = 'MESERO' AND m.Codigo = 'SERVICIO_HABITACION' AND rm.PuedeCrear = 0;
-- Instalaciones nuevas: el README menciona el puesto del Jefe General (sin rol: el rol JEFE solo lo da el aprovisionamiento)
-- Una base con Jefe ya aprovisionado (producción) conserva sus puestos tal cual
IF NOT EXISTS (SELECT 1 FROM rh.Puesto WHERE Nombre = 'Jefe General')
   AND NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol WHERE r.Codigo = 'JEFE')
    INSERT rh.Puesto(Nombre, IdRol, Activo) VALUES ('Jefe General', NULL, 1);
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: devuelve la versión pedida si está registrada; si no, la mayor anterior. Azure (1..N seguidas) responde igual que antes
CREATE OR ALTER PROCEDURE res.sp_VerificarEsquemaAplicacion @VersionRequerida INT
WITH EXECUTE AS OWNER
AS
BEGIN
 SET NOCOUNT ON;
 IF @VersionRequerida IS NULL OR @VersionRequerida<11 OR @VersionRequerida>999999
  THROW 51820,N'Contrato de esquema inválido.',1;
 SELECT IIF(EXISTS(SELECT 1 FROM dbo.VersionEsquema WHERE Version=@VersionRequerida),@VersionRequerida,
            ISNULL((SELECT MAX(Version) FROM dbo.VersionEsquema WHERE Version<@VersionRequerida),0)) AS [Value];
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: montos de los correos como en la API (₡92 654,00)
CREATE OR ALTER FUNCTION dbo.fn_Colones(@Monto DECIMAL(14,2)) RETURNS NVARCHAR(40)
AS
BEGIN
    RETURN CONCAT(N'₡', FORMAT(@Monto, N'N2', N'es-CR'));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CrearReserva
    @IdCliente INT, @FechaEntrada DATE, @FechaSalida DATE, @Canal VARCHAR(10), @Habitaciones VARCHAR(MAX),
    @CodigoDescuento VARCHAR(30) = NULL, @Observaciones VARCHAR(500) = NULL, @IdUsuario INT = NULL, @IdReserva INT OUTPUT, @VersionPoliticaAceptada INT = NULL, @AceptaPolitica BIT = 0, @ModalidadComprobante VARCHAR(24) = 'NORMAL', @IdPerfilFiscal INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @Canal = 'RECEPCION' EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'C';
    IF @Canal <> 'RECEPCION' AND (@IdUsuario IS NULL OR @IdUsuario <> @IdCliente)
        THROW 50101, N'El cliente debe aceptar su propia política de cancelaciones.', 1;
    DECLARE @CreacionUtc DATETIME2(0) = SYSUTCDATETIME(),
            @CheckInUtc DATETIME2(0) = CAST(DATEADD(HOUR, CAST(dbo.fn_Param('HORA_CHECKIN') AS INT),
                CAST(@FechaEntrada AS DATETIME2(0))) AT TIME ZONE 'Central America Standard Time' AT TIME ZONE 'UTC' AS DATETIME2(0));
    DECLARE @VersionNueva INT,@Activada BIT=1;
    DECLARE @Items TABLE (Fila INT IDENTITY(1,1) PRIMARY KEY, IdHabitacion INT NULL, IdTipoHabitacion INT NULL, Adultos INT NULL, Ninos INT NULL);
    DECLARE @IdDescCodigo INT, @IdDescFrec INT, @IdDesc INT, @Sub DECIMAL(12,2), @IdLinea INT;
    IF ISNULL(ISJSON(@Habitaciones), 0) = 0 THROW 50002, N'El detalle de habitaciones no es un JSON válido.', 1;
    INSERT @Items(IdHabitacion, IdTipoHabitacion, Adultos, Ninos)
    SELECT IdHabitacion, IdTipoHabitacion, Adultos, ISNULL(Ninos, 0)
    FROM OPENJSON(@Habitaciones) WITH (IdHabitacion INT, IdTipoHabitacion INT, Adultos INT, Ninos INT);
    IF NOT EXISTS (SELECT 1 FROM @Items) THROW 50003, N'Debe indicar al menos una habitación.', 1;
    IF EXISTS (SELECT 1 FROM @Items WHERE Adultos IS NULL OR Adultos < 1 OR Ninos < 0 OR Adultos + Ninos > 8)
        THROW 50004, N'Cada habitación necesita al menos un adulto y máximo 8 personas.', 1;
    -- 020: un tipo inexistente o sin capacidad no es "hotel lleno"
    IF EXISTS (SELECT 1 FROM @Items i WHERE i.IdHabitacion IS NULL AND i.IdTipoHabitacion IS NOT NULL
               AND NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion t WHERE t.IdTipoHabitacion = i.IdTipoHabitacion AND t.Activo = 1))
        THROW 50024, N'El tipo de habitación no existe o no está disponible.', 1;
    IF EXISTS (SELECT 1 FROM @Items i
               LEFT JOIN hab.Habitacion h ON h.IdHabitacion = i.IdHabitacion
               WHERE NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion t
                                 WHERE t.Activo = 1 AND t.CapacidadMaxima >= i.Adultos + i.Ninos
                                   AND (COALESCE(h.IdTipoHabitacion, i.IdTipoHabitacion) IS NULL
                                        OR t.IdTipoHabitacion = COALESCE(h.IdTipoHabitacion, i.IdTipoHabitacion))))
        THROW 50025, N'La cantidad de personas supera la capacidad máxima de ese tipo de habitación.', 1;
    EXEC res.sp_ValidarFechasReserva @FechaEntrada, @FechaSalida;
    IF NOT EXISTS (SELECT 1 FROM res.Cliente WHERE IdCliente = @IdCliente AND Activo = 1)
        THROW 50005, N'Cliente inexistente o inactivo.', 1;

    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;          -- también serializa el conteo de usos de los descuentos
        -- La 015 conserva la transición de la nueva 014. Una 014 antigua sin control sigue estricta.
        -- 020: sin OBJECT_ID (rol_api no ve la tabla y la política quedaba siempre obligatoria)
        SELECT @Activada=Activa FROM res.ActivacionPoliticaCancelacion WITH(UPDLOCK,HOLDLOCK) WHERE Id=1;
        IF @AceptaPolitica=1 AND @VersionPoliticaAceptada=2 SET @VersionNueva=2;
        ELSE IF @Activada=0 AND @VersionPoliticaAceptada IS NULL AND ISNULL(@AceptaPolitica,0)=0 SET @VersionNueva=1;
        ELSE THROW 50310,N'Debe aceptar o comunicar la política de cancelaciones vigente (versión 2).',1;
        EXEC res.sp_MantenimientoReservas @Silencioso = 1;

        IF @CodigoDescuento IS NOT NULL
        BEGIN
            SELECT @IdDescCodigo = IdDescuento FROM res.Descuento WHERE Codigo = @CodigoDescuento AND Clase = 'PROMOCION';
            IF @IdDescCodigo IS NULL OR res.fn_DescuentoAplicable(@IdDescCodigo, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50151, N'El código de descuento no existe, no está vigente o ya alcanzó su límite de usos.', 1;
        END

        SET @CreacionUtc = SYSUTCDATETIME();
        INSERT res.Reserva(IdCliente, FechaEntrada, FechaSalida, Canal, PorcentajeAnticipo, FechaExpiracion, Observaciones, CreadoPor, VersionPoliticaCancelacion, FechaCreacionPoliticaUtc, FechaCheckInPoliticaUtc)
        VALUES (@IdCliente, @FechaEntrada, @FechaSalida, @Canal, dbo.fn_Param('PCT_ANTICIPO'),
                DATEADD(MINUTE, CAST(dbo.fn_Param('MIN_EXPIRA_PENDIENTE') AS INT), SYSDATETIME()), @Observaciones, @IdUsuario, @VersionNueva,
                IIF(@VersionNueva=2,@CreacionUtc,NULL),IIF(@VersionNueva=2,@CheckInUtc,NULL));
        SET @IdReserva = SCOPE_IDENTITY();
        DECLARE @PerfilPropio BIT = IIF(@Canal='RECEPCION',0,1);
        EXEC fac.sp_GuardarPreferenciaReserva @IdReserva=@IdReserva, @Modalidad=@ModalidadComprobante,
            @IdPerfilFiscal=@IdPerfilFiscal, @IdUsuario=@IdUsuario, @Propio=@PerfilPropio, @Crear=1;
        IF @VersionNueva=2 INSERT res.AceptacionPoliticaCancelacion(IdReserva, Version, IdCliente, IdUsuario, Canal, Evidencia, FechaUtc)
        VALUES (@IdReserva, 2, @IdCliente, @IdUsuario, @Canal,
            IIF(@Canal = 'RECEPCION', 'EMPLEADO_CONFIRMA_COMUNICACION_VERBAL', 'CLIENTE_ACEPTA_EXPRESAMENTE'), @CreacionUtc);

        DECLARE @Fila INT = 1, @Max INT = (SELECT MAX(Fila) FROM @Items), @IdHab INT, @IdTipo INT, @Ad INT, @Ni INT;
        WHILE @Fila <= @Max
        BEGIN
            SELECT @IdHab = IdHabitacion, @IdTipo = IdTipoHabitacion, @Ad = Adultos, @Ni = Ninos FROM @Items WHERE Fila = @Fila;
            IF @IdHab IS NOT NULL AND res.fn_HabitacionDisponible(@IdHab, @FechaEntrada, @FechaSalida, NULL) = 0
                THROW 50011, N'La habitación seleccionada ya no está disponible para esas fechas.', 1;
            IF @IdHab IS NULL
            BEGIN
                SELECT TOP (1) @IdHab = h.IdHabitacion
                FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
                WHERE h.Activa = 1 AND t.Activo = 1 AND t.CapacidadMaxima >= @Ad + @Ni
                  AND (@IdTipo IS NULL OR t.IdTipoHabitacion = @IdTipo)
                  AND res.fn_HabitacionDisponible(h.IdHabitacion, @FechaEntrada, @FechaSalida, NULL) = 1
                ORDER BY t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
                -- 020: si pidió un tipo, se nombra el tipo agotado (puede haber otros libres)
                IF @IdHab IS NULL AND @IdTipo IS NOT NULL
                BEGIN
                    DECLARE @MsgTipo NVARCHAR(300) = CONCAT(N'No quedan habitaciones de tipo ',
                        (SELECT Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipo),
                        N' para esas fechas y cantidad de personas.');
                    THROW 50010, @MsgTipo, 1;
                END
                IF @IdHab IS NULL
                    THROW 50010, N'No hay habitaciones disponibles para esas fechas y cantidad de personas (hotel lleno).', 1;
            END
            INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase, PrecioNoche, PrecioPersonaExtra)
            SELECT @IdReserva, h.IdHabitacion, @FechaEntrada, @FechaSalida, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.IdHabitacion = @IdHab;
            SET @IdLinea = SCOPE_IDENTITY();
            EXEC res.sp_GenerarNoches @IdLinea;
            SET @Fila += 1;
        END

        EXEC res.sp_RecalcularReserva @IdReserva;

        -- Descuento: el que más rebaje del hospedaje entre el código ingresado y el de cliente frecuente
        SELECT @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
        SELECT TOP (1) @IdDescFrec = d.IdDescuento FROM res.Descuento d
        WHERE d.Clase = 'CLIENTE_FRECUENTE' AND res.fn_DescuentoAplicable(d.IdDescuento, @IdCliente, @FechaEntrada, @FechaSalida, NULL) = 1
        ORDER BY res.fn_MontoDescuento(d.IdDescuento, @Sub) DESC, d.IdDescuento;
        SET @IdDesc = CASE WHEN @IdDescCodigo IS NULL THEN @IdDescFrec
                           WHEN @IdDescFrec   IS NULL THEN @IdDescCodigo
                           WHEN res.fn_MontoDescuento(@IdDescFrec, @Sub) > res.fn_MontoDescuento(@IdDescCodigo, @Sub) THEN @IdDescFrec
                           ELSE @IdDescCodigo END;
        IF @IdDesc IS NOT NULL
        BEGIN
            UPDATE res.Reserva SET IdDescuento = @IdDesc WHERE IdReserva = @IdReserva;
            EXEC res.sp_RecalcularReserva @IdReserva;
        END

        -- Si el anticipo configurado es 0%, se confirma de una vez
        UPDATE res.Reserva SET Estado = 'CONFIRMADA', FechaExpiracion = NULL
        WHERE IdReserva = @IdReserva AND AnticipoRequerido = 0;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' registrada'),
               CONCAT(N'Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ', CONVERT(CHAR(10), r.FechaSalida, 103),
                      N' fue registrada. Total: ', dbo.fn_Colones(r.Total), N'. Anticipo requerido: ', dbo.fn_Colones(r.AnticipoRequerido),
                      IIF(r.Estado = 'PENDIENTE', CONCAT(N', pagar antes de ', FORMAT(r.FechaExpiracion, 'dd/MM/yyyy HH:mm')), N''), N'.'),
               'RESERVA_CREADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.IdReserva, r.CodigoReserva, r.Estado, r.Subtotal, d.Nombre AS Descuento, r.MontoDescuento, r.MontoImpuesto, r.Total,
           r.AnticipoRequerido, r.FechaExpiracion
    FROM res.Reserva r LEFT JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
    SELECT lin.IdReservaHabitacion, h.Codigo, lin.Adultos, lin.Ninos, lin.PersonasExtra, lin.Noches, lin.MontoTotal
    FROM res.ReservaHabitacion lin JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion WHERE lin.IdReserva = @IdReserva;
    SELECT Numero, Concepto, MontoProgramado, FechaLimite, Estado FROM res.Abono WHERE IdReserva = @IdReserva ORDER BY Numero;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: medio de pago de Hacienda (el método con el que más se pagó), igual que RepositorioFacturacion
CREATE OR ALTER PROCEDURE fac.sp_AsignarMedioPago @IdFactura INT
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE f SET MedioPago = m.Codigo
    FROM fac.Factura f
    CROSS APPLY (SELECT TOP (1) CASE p.Metodo WHEN 'EFECTIVO' THEN '01' WHEN 'TARJETA' THEN '02'
                                              WHEN 'TRANSFERENCIA' THEN '04' WHEN 'SINPE' THEN '06' END AS Codigo
                 FROM res.Pago p WHERE p.IdReserva = f.IdReserva AND p.Anulado = 0 AND p.TipoMovimiento <> 'REEMBOLSO'
                 GROUP BY p.Metodo ORDER BY SUM(p.Monto) DESC, p.Metodo) m
    WHERE f.IdFactura = @IdFactura AND f.MedioPago IS NULL AND f.EstadoHacienda = 'PENDIENTE' AND m.Codigo IS NOT NULL;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
/* Factura de la estadía con detalle para Hacienda:
   - Hospedaje: una línea por habitación y tramo de tarifa (temporada alta, baja o regular)
   - Servicio a la habitación: una línea por producto (13% IVA) + una línea de cargo por servicio (sin IVA)
   - El descuento de la reservación se aplica POR LÍNEA según a qué aplica; si es un monto fijo se prorratea */
CREATE OR ALTER PROCEDURE fac.sp_GenerarFacturaEstadia @IdReserva INT, @IdUsuario INT = NULL, @IdFactura INT OUTPUT, @DesdeCheckOut BIT = 0
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    DECLARE @L fac.tp_LineaFactura;
    DECLARE @Eleg TABLE (Orden INT PRIMARY KEY, Bruto DECIMAL(12,2));
    DECLARE @IVA DECIMAL(5,2) = dbo.fn_Param('PCT_IVA'), @PctServ DECIMAL(5,2) = dbo.fn_Param('PCT_SERVICIO'),
            @IdDesc INT, @TipoDesc VARCHAR(10), @ValorDesc DECIMAL(12,2), @AplicaA VARCHAR(19), @NomDesc VARCHAR(80),
            @Base DECIMAL(12,2), @Fijo DECIMAL(12,2);
    BEGIN TRY
        IF @tc = 0 BEGIN TRAN;
        -- 020: una estadía en curso solo se factura dentro del check-out (si no, el check-out queda bloqueado)
        IF NOT EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva
                       AND (Estado = 'CHECKOUT' OR (Estado = 'CHECKIN' AND @DesdeCheckOut = 1)))
            THROW 50060, N'La estadía se factura al hacer el check-out.', 1;
        IF EXISTS (SELECT 1 FROM fac.Factura WHERE IdReserva = @IdReserva AND Estado <> 'ANULADA' AND TipoDocumento <> 'NC')
            THROW 50061, N'La reservación ya tiene un comprobante vigente. Anúlelo antes de emitir otro.', 1;

        -- Hospedaje y personas extra: tramos continuos de noches con el mismo precio pactado
        WITH n AS (
            SELECT lin.IdReservaHabitacion, h.Codigo, t.CodigoCabys, lin.PersonasExtra,
                   x.Fecha, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra,
                   DATEDIFF(DAY, '20000101', x.Fecha)
                   - ROW_NUMBER() OVER (PARTITION BY lin.IdReservaHabitacion, x.IdTemporada, x.PrecioNoche, x.PrecioPersonaExtra
                                        ORDER BY x.Fecha) AS Tramo
            FROM res.ReservaHabitacion lin
            JOIN hab.Habitacion h     ON h.IdHabitacion = lin.IdHabitacion
            JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            JOIN res.ReservaHabitacionNoche x ON x.IdReservaHabitacion = lin.IdReservaHabitacion
                                             AND x.Fecha >= lin.FechaDesde AND x.Fecha < lin.FechaHasta
            WHERE lin.IdReserva = @IdReserva AND lin.Estado <> 'CANCELADA'
        ), g AS (
            SELECT IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra,
                   MIN(Fecha) AS Desde, DATEADD(DAY, 1, MAX(Fecha)) AS Hasta, COUNT(*) AS Noches
            FROM n
            GROUP BY IdReservaHabitacion, Codigo, CodigoCabys, PersonasExtra, IdTemporada, PrecioNoche, PrecioPersonaExtra, Tramo
        )
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdReservaHabitacion)
        SELECT z.TipoLinea, z.CodigoCabys, z.Descripcion, z.Cantidad, z.PrecioUnitario, @IVA, z.IdReservaHabitacion
        FROM (SELECT 1 AS Ord, g.IdReservaHabitacion, g.Desde, 'HOSPEDAJE' AS TipoLinea, g.CodigoCabys,
                     CONCAT('Hospedaje hab. ', g.Codigo, ISNULL(' - ' + tm.Nombre, ''), ' (', CONVERT(CHAR(10), g.Desde, 103),
                            ' - ', CONVERT(CHAR(10), g.Hasta, 103), ')') AS Descripcion,
                     CAST(g.Noches AS DECIMAL(10,2)) AS Cantidad, g.PrecioNoche AS PrecioUnitario
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              UNION ALL
              SELECT 2, g.IdReservaHabitacion, g.Desde, 'PERSONA_EXTRA', g.CodigoCabys,
                     CONCAT('Persona(s) extra hab. ', g.Codigo, ': ', g.PersonasExtra, ' x ', g.Noches, ' noche(s)',
                            ISNULL(' - ' + tm.Nombre, '')),
                     CAST(g.Noches * g.PersonasExtra AS DECIMAL(10,2)), g.PrecioPersonaExtra
              FROM g LEFT JOIN hab.Temporada tm ON tm.IdTemporada = g.IdTemporada
              WHERE g.PersonasExtra > 0 AND g.PrecioPersonaExtra > 0) z
        ORDER BY z.IdReservaHabitacion, z.Desde, z.Ord;

        -- Servicio a la habitación
        INSERT @L(TipoLinea, CodigoCabys, Descripcion, Cantidad, PrecioUnitario, PorcentajeImpuesto, IdPedido)
        SELECT s.TipoLinea, s.CodigoCabys, s.Descripcion, s.Cantidad, s.PrecioUnitario, s.PctImp, s.IdPedido
        FROM (SELECT p.IdPedido, 1 AS Ord, pd.IdPedidoDetalle AS Sub, 'SERVICIO_HABITACION' AS TipoLinea, pm.CodigoCabys,
                     LEFT(CONCAT('Pedido #', p.IdPedido, ': ', CAST(pm.Nombre AS VARCHAR(80))), 200) AS Descripcion,
                     CAST(pd.Cantidad AS DECIMAL(10,2)) AS Cantidad, pd.PrecioUnitario, @IVA AS PctImp
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              JOIN coc.PedidoDetalle pd ON pd.IdPedido = p.IdPedido
              JOIN coc.ProductoMenu pm  ON pm.IdProducto = pd.IdProducto
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0
              UNION ALL
              SELECT p.IdPedido, 2, 0, 'CARGO_SERVICIO', NULL,
                     CONCAT('Cargo por servicio ', @PctServ, '% - pedido #', p.IdPedido), 1, p.CargoServicio, 0
              FROM coc.Pedido p
              JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
              WHERE lin.IdReserva = @IdReserva AND p.Estado = 'ENTREGADO' AND p.Facturado = 0 AND p.CargoServicio > 0) s
        ORDER BY s.IdPedido, s.Ord, s.Sub;

        -- Descuento por línea
        SELECT @IdDesc = d.IdDescuento, @TipoDesc = d.Tipo, @ValorDesc = d.Valor, @AplicaA = d.AplicaA, @NomDesc = d.Nombre
        FROM res.Reserva r JOIN res.Descuento d ON d.IdDescuento = r.IdDescuento WHERE r.IdReserva = @IdReserva;
        IF @IdDesc IS NOT NULL
        BEGIN
            INSERT @Eleg(Orden, Bruto)
            SELECT Orden, CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) FROM @L
            WHERE CAST(Cantidad * PrecioUnitario AS DECIMAL(12,2)) > 0
              AND (   (TipoLinea IN ('HOSPEDAJE','PERSONA_EXTRA') AND @AplicaA IN ('HOSPEDAJE','TODO'))
                   OR (TipoLinea = 'SERVICIO_HABITACION'         AND @AplicaA IN ('SERVICIO_HABITACION','TODO')));
            IF @TipoDesc = 'PORCENTAJE'
                UPDATE l SET IdDescuento = @IdDesc, PorcentajeDescuento = @ValorDesc,
                             MontoDescuento = ROUND(e.Bruto * @ValorDesc / 100, 2), NaturalezaDescuento = @NomDesc
                FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
            ELSE
            BEGIN
                SELECT @Base = ISNULL(SUM(Bruto), 0) FROM @Eleg;
                SET @Fijo = IIF(@ValorDesc > @Base, @Base, @ValorDesc);
                IF @Base > 0
                BEGIN
                    UPDATE l SET IdDescuento = @IdDesc, MontoDescuento = ROUND(@Fijo * e.Bruto / @Base, 2), NaturalezaDescuento = @NomDesc
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                    -- el residuo del redondeo va a la línea más grande
                    UPDATE @L SET MontoDescuento = MontoDescuento + (@Fijo - (SELECT SUM(MontoDescuento) FROM @L))
                    WHERE Orden = (SELECT TOP (1) Orden FROM @Eleg ORDER BY Bruto DESC, Orden);
                    UPDATE l SET PorcentajeDescuento = ROUND(l.MontoDescuento * 100 / e.Bruto, 2)
                    FROM @L l JOIN @Eleg e ON e.Orden = l.Orden;
                END
            END
        END

        EXEC fac.sp_EmitirComprobante @IdReserva, 'ESTADIA', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
        UPDATE coc.Pedido SET Facturado = 1 WHERE IdPedido IN (SELECT IdPedido FROM @L WHERE IdPedido IS NOT NULL);
        UPDATE f SET Estado = 'PAGADA' FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva
        WHERE f.IdFactura = @IdFactura AND r.MontoPagado >= f.Total;
        EXEC fac.sp_AsignarMedioPago @IdFactura;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT f.ReceptorCorreo,
               -- 020: la factura normal no se anuncia como electrónica ni lleva clave
               IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', CONCAT(N'Factura ', f.NumeroFactura),
                   CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', N'Tiquete electrónico '), f.Consecutivo)),
               CONCAT(N'Gracias por su estadía. Total facturado: ', dbo.fn_Colones(f.Total),
                      IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', N'', CONCAT(N'. Clave: ', f.Clave)), N'.'),
               'FACTURA_EMITIDA', f.IdFactura
        FROM fac.Factura f LEFT JOIN fac.DatosComprobante dc ON dc.IdFactura = f.IdFactura WHERE f.IdFactura = @IdFactura;
        IF @tc = 0 COMMIT;
    END TRY
    BEGIN CATCH
        IF @tc = 0 AND @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_CheckOut @IdReserva INT,@IdUsuario INT AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Salida DATE,@Corte DATE,@Cliente INT,@Factura INT,@Hoy DATE=CONVERT(DATE,dbo.fn_AhoraCostaRica());
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Salida=FechaSalida,@Cliente=IdCliente FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado='CHECKOUT' SELECT @Factura=IdFactura FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='CHECKOUT';
  IF @Factura IS NULL
  BEGIN
   IF @Estado IS NULL OR @Estado<>'CHECKIN' THROW 50050,N'Solo se hace check-out de una reservación con check-in.',1;
   IF EXISTS(SELECT 1 FROM coc.Pedido p JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=p.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND p.Estado NOT IN('ENTREGADO','CANCELADO'))
    THROW 50051,N'Hay pedidos de servicio a la habitación sin entregar.',1;
   -- 020: una salida anticipada no recorta la estadía: se cobran todas las noches reservadas
   UPDATE res.ReservaHabitacion SET Estado='FINALIZADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
   EXEC res.sp_RecalcularReserva @IdReserva;
   EXEC fac.sp_GenerarFacturaEstadia @IdReserva,@IdUsuario,@Factura OUTPUT,@DesdeCheckOut=1;
   UPDATE res.Reserva SET Estado='CHECKOUT',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
   UPDATE h SET Estado='LIMPIEZA' FROM hab.Habitacion h WHERE h.Estado='OCUPADA'
   AND EXISTS(SELECT 1 FROM res.ReservaHabitacion l WHERE l.IdReserva=@IdReserva AND l.IdHabitacion=h.IdHabitacion AND l.Estado='FINALIZADA');
   UPDATE t SET Estado='EXPIRADA',FechaRevocacion=SYSDATETIME() FROM hab.TarjetaHabitacion t JOIN res.ReservaHabitacion l ON l.IdReservaHabitacion=t.IdReservaHabitacion WHERE l.IdReserva=@IdReserva AND t.Estado='ACTIVA';
   UPDATE res.Cliente SET EstadiasCompletadas=EstadiasCompletadas+1,EsFrecuente=IIF(EstadiasCompletadas+1>=dbo.fn_Param('ESTADIAS_CLIENTE_FRECUENTE'),1,EsFrecuente) WHERE IdCliente=@Cliente;
   INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,IdFactura) VALUES(@IdReserva,'CHECKOUT',@IdUsuario,@Factura);
  END;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 SELECT f.IdFactura,f.TipoDocumento,f.Consecutivo,f.Clave,f.Subtotal,f.Descuento,f.Impuesto,f.Total,f.Estado,r.MontoPagado,
 IIF(f.Total>r.MontoPagado,f.Total-r.MontoPagado,0) SaldoPorCobrar,IIF(r.MontoPagado>f.Total,r.MontoPagado-f.Total,0) SaldoAFavorCliente
 FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva=f.IdReserva WHERE f.IdFactura=@Factura;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Llega un huésped con vehículo: se asigna un espacio libre. La fecha y hora de entrada las pone la BD
CREATE OR ALTER PROCEDURE hab.sp_RegistrarEntradaParqueo
    @IdEspacio INT, @IdReserva INT, @Placa VARCHAR(20), @TipoVehiculo VARCHAR(12),
    @Observaciones VARCHAR(300) = NULL, @IdUsuario INT, @IdEstancia INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoEspacio VARCHAR(12), @Activo BIT, @EstadoReserva VARCHAR(12);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PARQUEO', 'C';
    SET @Placa = hab.fn_NormalizarPlaca(@Placa);
    IF @Placa IS NULL OR LEN(@Placa) < 2 OR LEN(@Placa) > 10 OR @Placa LIKE '%[^A-Z0-9]%'
        THROW 50209, N'La placa no es válida (letras y números, de 2 a 10 caracteres).', 1;
    IF adm.fn_ServicioAbierto('PARQUEO') = 0
        THROW 50210, N'El parqueo está fuera de su horario de funcionamiento.', 1;
    SELECT @EstadoReserva = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @EstadoReserva IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @EstadoReserva NOT IN ('CONFIRMADA','CHECKIN')
        THROW 50211, N'El parqueo es para huéspedes con una reservación confirmada o en estadía.', 1;
    -- 020: una reservación futura todavía no usa el parqueo
    IF @EstadoReserva = 'CONFIRMADA' AND EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva
                                                 AND FechaEntrada > CONVERT(DATE, dbo.fn_AhoraCostaRica()))
        THROW 50215, N'El vehículo puede ingresar a partir del día de llegada de la reservación.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @TipoEspacio = Tipo, @Activo = Activo FROM hab.EspacioParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio;
        IF @TipoEspacio IS NULL THROW 50200, N'El espacio de parqueo no existe.', 1;
        IF @Activo = 0 THROW 50202, N'El espacio de parqueo está desactivado.', 1;
        IF @TipoEspacio = 'MOTOCICLETA' AND @TipoVehiculo <> 'MOTOCICLETA'
            THROW 50208, N'Ese espacio es solo para motocicletas.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE IdEspacio = @IdEspacio AND FechaSalida IS NULL)
            THROW 50201, N'El espacio ya está ocupado. Elija otro espacio disponible.', 1;
        IF EXISTS (SELECT 1 FROM hab.EstanciaParqueo WITH (UPDLOCK, HOLDLOCK) WHERE Placa = @Placa AND FechaSalida IS NULL)
            THROW 50204, N'Ese vehículo ya está registrado dentro del parqueo.', 1;
        INSERT hab.EstanciaParqueo(IdEspacio, IdReserva, Placa, TipoVehiculo, Observaciones, RegistradoPor)
        VALUES (@IdEspacio, @IdReserva, @Placa, @TipoVehiculo, NULLIF(LTRIM(RTRIM(@Observaciones)), ''), @IdUsuario);
        SET @IdEstancia = SCOPE_IDENTITY();
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE hab.sp_AsignarTecnicoMantenimiento @IdSolicitud INT, @IdTecnico INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'MANTENIMIENTO', 'E';
    IF NOT EXISTS (SELECT 1 FROM rh.Empleado WHERE IdEmpleado = @IdTecnico AND Activo = 1)
        THROW 50232, N'El técnico indicado no es un empleado activo.', 1;
    -- 020: mismo criterio que hab.sp_ListarTecnicosMantenimiento
    IF NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol = ur.IdRol
                   WHERE ur.IdUsuario = @IdTecnico AND r.Codigo = 'MANTENIMIENTO' AND r.Activo = 1)
        THROW 50237, N'El empleado indicado no es técnico de mantenimiento.', 1;
    UPDATE hab.SolicitudMantenimiento SET IdTecnico = @IdTecnico
    WHERE IdSolicitud = @IdSolicitud AND Estado IN ('PENDIENTE','EN_PROCESO');
    IF @@ROWCOUNT = 0
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM hab.SolicitudMantenimiento WHERE IdSolicitud = @IdSolicitud)
            THROW 50230, N'La solicitud de mantenimiento no existe.', 1;
        THROW 50236, N'La solicitud ya está cerrada.', 1;
    END
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Penalización ya cobrada con lo pagado (cancelación o no-show): se emite y queda PAGADA
CREATE OR ALTER PROCEDURE fac.sp_FacturarPenalizacion @IdReserva INT, @Monto DECIMAL(12,2), @Descripcion VARCHAR(200),
                                             @IdUsuario INT, @IdFactura INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @L fac.tp_LineaFactura;
    INSERT @L(TipoLinea, Descripcion, Cantidad, PrecioUnitario) VALUES ('PENALIZACION', @Descripcion, 1, @Monto);
    EXEC fac.sp_EmitirComprobante @IdReserva, 'PENALIZACION', @L, @IdUsuario, NULL, NULL, @IdFactura OUTPUT;
    UPDATE fac.Factura SET Estado = 'PAGADA' WHERE IdFactura = @IdFactura AND Estado = 'EMITIDA';
    EXEC fac.sp_AsignarMedioPago @IdFactura;
    -- 020: el cliente recibe también el comprobante de la penalización
    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT f.ReceptorCorreo,
           IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', CONCAT(N'Factura ', f.NumeroFactura),
               CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', N'Tiquete electrónico '), f.Consecutivo)),
           CONCAT(N'Se emitió el comprobante de la penalización de la reserva ', r.CodigoReserva, N' por ', dbo.fn_Colones(f.Total),
                  N', cubierto con lo que ya había pagado.', IIF(ISNULL(dc.Modalidad, 'NORMAL') = 'NORMAL', N'', CONCAT(N' Clave: ', f.Clave, N'.'))),
           'FACTURA_EMITIDA', f.IdFactura
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva
    LEFT JOIN fac.DatosComprobante dc ON dc.IdFactura = f.IdFactura
    WHERE f.IdFactura = @IdFactura;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_RegistrarNoShow @IdReserva INT,@IdUsuario INT,@Motivo NVARCHAR(500),@MontoPagadoEsperado DECIMAL(12,2)=NULL,@PorcentajeEsperado DECIMAL(5,2)=NULL AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RECEPCION','E';
 EXEC seg.sp_ExigirPermiso @IdUsuario,'RESERVAS','A';
 IF NOT EXISTS(SELECT 1 FROM rh.Empleado WHERE IdEmpleado=@IdUsuario AND Activo=1) THROW 50100,N'Empleado no disponible.',1;
 IF ISNULL(LEN(LTRIM(RTRIM(@Motivo))),0)<10 THROW 50421,N'Indique el motivo y la comprobación de la ausencia (al menos 10 caracteres).',1;
 DECLARE @Estado VARCHAR(12),@Entrada DATE,@Neto DECIMAL(12,2),@Pct DECIMAL(5,2)=dbo.fn_Param('PCT_PENALIZACION_NO_SHOW'),@Retenido DECIMAL(12,2),@Factura INT,@Desc VARCHAR(200);
 IF @Pct IS NULL OR @Pct NOT BETWEEN 0 AND 100 THROW 50421,N'El porcentaje de no-show configurado es inválido.',1;
 BEGIN TRY
  BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  SELECT @Estado=Estado,@Entrada=FechaEntrada,@Neto=MontoPagado FROM res.Reserva WITH(UPDLOCK,HOLDLOCK) WHERE IdReserva=@IdReserva;
  IF @Estado IS NULL THROW 50030,N'La reservación no existe.',1;
  IF @Estado='NO_SHOW' AND EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW')
  BEGIN
   IF NOT EXISTS(SELECT 1 FROM res.OperacionEstadia WHERE IdReserva=@IdReserva AND Tipo='NO_SHOW' AND IdUsuario=@IdUsuario AND Motivo=LTRIM(RTRIM(@Motivo)))
    THROW 50423,N'La ausencia ya fue confirmada. Se conserva su motivo y responsable original.',1;
   COMMIT; RETURN;
  END;
  IF @Estado<>'CONFIRMADA' THROW 50422,N'Solo se registra ausencia de una reserva confirmada sin check-in.',1;
  IF CONVERT(DATE,dbo.fn_AhoraCostaRica())<=@Entrada THROW 50422,N'La ausencia solo puede confirmarse a partir del día siguiente a la llegada prevista, en horario de Costa Rica.',1;
  IF @MontoPagadoEsperado IS NULL OR @PorcentajeEsperado IS NULL OR @MontoPagadoEsperado<>@Neto OR @PorcentajeEsperado<>@Pct
   THROW 50425,N'Cambiaron los pagos o la retención desde la revisión. Actualice el resumen antes de confirmar la ausencia.',1;
  SET @Neto=IIF(@Neto>0,@Neto,0); SET @Retenido=ROUND(@Neto*@Pct/100,2);
  UPDATE res.ReservaHabitacion SET Estado='CANCELADA' WHERE IdReserva=@IdReserva AND Estado='ACTIVA';
  UPDATE res.Abono SET Estado='ANULADO' WHERE IdReserva=@IdReserva AND Estado IN('PENDIENTE','VENCIDO');
  UPDATE res.Reserva SET Estado='NO_SHOW',FechaModificacion=SYSDATETIME() WHERE IdReserva=@IdReserva;
  IF @Retenido>0
  BEGIN
   SET @Desc=CONCAT('Penalización por no presentarse (',@Pct,'% de lo pagado neto)');
   EXEC fac.sp_FacturarPenalizacion @IdReserva,@Retenido,@Desc,@IdUsuario,@Factura OUTPUT;
  END;
  INSERT res.OperacionEstadia(IdReserva,Tipo,IdUsuario,Motivo,IdFactura,PorcentajeRetencion,MontoRecibido,MontoRetenido,MaximoReembolsable)
   VALUES(@IdReserva,'NO_SHOW',@IdUsuario,LTRIM(RTRIM(@Motivo)),@Factura,@Pct,@Neto,@Retenido,@Neto-@Retenido);
  -- 020: aviso al cliente (tipo desactivable en Configuración)
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
  SELECT pe.Correo,CONCAT(N'Reserva ',r.CodigoReserva,N' no presentada'),
   CONCAT(N'Registramos que no se presentó a su reserva del ',CONVERT(CHAR(10),r.FechaEntrada,103),N'. Las habitaciones fueron liberadas.',
          IIF(@Retenido>0,CONCAT(N' Se retuvo ',dbo.fn_Colones(@Retenido),N' de lo pagado como penalización.'),N'')),
   'RESERVA_NO_SHOW',r.IdReserva
  FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente WHERE r.IdReserva=@IdReserva;
  COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Recuperación de contraseña y comprobantes electrónicos no se pueden desactivar (el CHECK lo impide)
CREATE OR ALTER PROCEDURE adm.sp_GuardarPreferenciaNotificacion @Tipo VARCHAR(30), @Activa BIT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    IF @Tipo NOT IN ('RESERVA_CREADA','RESERVA_CONFIRMADA','RESERVA_CANCELADA','RESERVA_EXPIRADA','CAMBIO_RESERVA','ABONO_VENCIDO','RESERVA_NO_SHOW')
        THROW 50286, N'Ese tipo de correo no se puede desactivar (seguridad o comprobantes electrónicos).', 1;
    BEGIN TRY
        BEGIN TRAN;
        UPDATE adm.PreferenciaNotificacion WITH (UPDLOCK, HOLDLOCK)
        SET Activa = @Activa, FechaModificacion = SYSDATETIME(), ModificadoPor = @IdUsuario WHERE Tipo = @Tipo;
        IF @@ROWCOUNT = 0
            INSERT adm.PreferenciaNotificacion(Tipo, Activa, ModificadoPor) VALUES (@Tipo, @Activa, @IdUsuario);
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE adm.sp_ListarPreferenciasNotificacion @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'V';
    SELECT t.Tipo, t.Descripcion, CAST(ISNULL(p.Activa, 1) AS BIT) AS Activa, p.FechaModificacion
    FROM (VALUES ('RESERVA_CREADA', 'Reservación registrada'), ('RESERVA_CONFIRMADA', 'Anticipo recibido / reservación confirmada'),
                 ('RESERVA_CANCELADA', 'Reservación cancelada'), ('RESERVA_EXPIRADA', 'Reservación expirada sin anticipo'),
                 ('CAMBIO_RESERVA', 'Cambios en la reservación'), ('ABONO_VENCIDO', 'Abono vencido'), ('RESERVA_NO_SHOW', 'Reservación no presentada')) t(Tipo, Descripcion)
    LEFT JOIN adm.PreferenciaNotificacion p ON p.Tipo = t.Tipo
    ORDER BY t.Tipo;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE coc.sp_CancelarPedido @IdPedido INT, @Motivo VARCHAR(200), @IdClienteSolicitante INT = NULL, @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'A';
    DECLARE @Estado VARCHAR(15), @IdCliente INT;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = p.Estado, @IdCliente = r.IdCliente
        FROM coc.Pedido p WITH (UPDLOCK, HOLDLOCK)
        JOIN res.ReservaHabitacion lin ON lin.IdReservaHabitacion = p.IdReservaHabitacion
        JOIN res.Reserva r ON r.IdReserva = lin.IdReserva
        WHERE p.IdPedido = @IdPedido;
        IF @Estado IS NULL THROW 50081, N'El pedido no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        -- 020: el mensaje dice en qué etapa está
        IF @Estado = 'ENTREGADO' THROW 50084, N'El pedido ya fue entregado: no se puede cancelar.', 1;
        IF @Estado = 'CANCELADO' THROW 50085, N'El pedido ya estaba cancelado.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADO')
            THROW 50083, N'El pedido ya está en preparación: la cancelación está bloqueada.', 1;
        UPDATE coc.Pedido SET Estado = 'CANCELADO', FechaCancelado = SYSDATETIME(), MotivoCancelacion = @Motivo
        WHERE IdPedido = @IdPedido;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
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
  -- 020: si el pedido está antes de la etapa esperada, el usuario quiso saltarse una
  IF @Actual<>@Esperado AND CHARINDEX(','+@Actual+',',',PENDIENTE,CONFIRMADO,EN_PREPARACION,EMPAQUETADO,EN_CAMINO,')
                            < CHARINDEX(','+@Esperado+',',',PENDIENTE,CONFIRMADO,EN_PREPARACION,EMPAQUETADO,EN_CAMINO,')
  BEGIN
   DECLARE @msg NVARCHAR(300)=CONCAT(N'El pedido está en ',REPLACE(@Actual,'_',' '),N': antes debe pasar a ',REPLACE(@Esperado,'_',' '),N'.');
   THROW 50411,@msg,1;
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
-- Bebida lista. Si el pedido es solo de bar y ya no quedan bebidas por preparar, pasa a EMPAQUETADO
-- (listo para que el mesero lo lleve, igual que un pedido de cocina)
CREATE OR ALTER PROCEDURE coc.sp_MarcarListoBar @IdPedidoDetalle INT, @IdUsuario INT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdPedido INT, @Area VARCHAR(6), @EstadoPedido VARCHAR(15), @SoloBar BIT, @EstadoLinea VARCHAR(15);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCTELERIA', 'E';
    BEGIN TRY
        BEGIN TRAN;
        SELECT @IdPedido = d.IdPedido, @Area = c.Area, @EstadoPedido = p.Estado
        FROM coc.PedidoDetalle d
        JOIN coc.Pedido p WITH (UPDLOCK, HOLDLOCK) ON p.IdPedido = d.IdPedido
        JOIN coc.ProductoMenu pm ON pm.IdProducto = d.IdProducto
        JOIN coc.CategoriaMenu c ON c.IdCategoria = pm.IdCategoria
        WHERE d.IdPedidoDetalle = @IdPedidoDetalle;
        IF @IdPedido IS NULL THROW 50257, N'La línea del pedido no existe.', 1;
        IF @Area <> 'BAR' THROW 50258, N'Ese producto lo prepara la cocina, no el bar.', 1;
        IF @EstadoPedido NOT IN ('PENDIENTE','CONFIRMADO','EN_PREPARACION')
            THROW 50252, N'El pedido ya no admite preparación (está listo, entregado o cancelado).', 1;
        SELECT @EstadoLinea = Estado FROM coc.PreparacionBar WITH (UPDLOCK, HOLDLOCK) WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @EstadoLinea = 'LISTO' THROW 50253, N'Esa bebida ya está lista.', 1;
        -- 020: sin inicio no hay tiempo de preparación
        IF @EstadoLinea IS NULL THROW 50255, N'Inicie la preparación de la bebida antes de marcarla lista.', 1;
        UPDATE coc.PreparacionBar SET Estado = 'LISTO', FechaListo = SYSDATETIME() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        SELECT @SoloBar = SoloBar FROM coc.fn_LineasBar() WHERE IdPedidoDetalle = @IdPedidoDetalle;
        IF @SoloBar = 1 AND NOT EXISTS (SELECT 1 FROM coc.PedidoDetalle d
                                        LEFT JOIN coc.PreparacionBar b ON b.IdPedidoDetalle = d.IdPedidoDetalle
                                        WHERE d.IdPedido = @IdPedido AND ISNULL(b.Estado, '') <> 'LISTO')
            EXEC coc.sp_AvanzarPedidoBar @IdPedido, 'EMPAQUETADO', @IdUsuario;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Las horas de un periodo ya aprobado o pagado no cambian: cambiarlas descuadraría lo que se pagó
CREATE OR ALTER TRIGGER rh.trg_RegistroHoras_Control ON rh.RegistroHoras AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50133, N'Un registro de horas no cambia de empleado: regístrelo de nuevo.', 1;
    -- 020: solo días ya trabajados (hora de Costa Rica)
    IF EXISTS (SELECT 1 FROM inserted i LEFT JOIN deleted d ON d.IdRegistro = i.IdRegistro
               WHERE (d.IdRegistro IS NULL OR i.Fecha <> d.Fecha OR i.HorasOrdinarias <> d.HorasOrdinarias OR i.HorasExtra <> d.HorasExtra)
                 AND i.Fecha > CONVERT(DATE, dbo.fn_AhoraCostaRica()))
        THROW 50134, N'No se registran horas de días que todavía no han pasado.', 1;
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
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_SolicitarCancelacionExcepcional
    @IdReserva INT, @PorcentajePenalizacion DECIMAL(5,2), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @PctPolitica DECIMAL(5,2), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @PorcentajePenalizacion IS NULL OR @PorcentajePenalizacion < 0 OR @PorcentajePenalizacion > 100
        THROW 50273, N'El porcentaje de penalización debe estar entre 0 y 100.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;
    DECLARE @FechaCalculo DATETIME2(0) = CASE WHEN EXISTS (
        SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
        THEN SYSUTCDATETIME() ELSE SYSDATETIME() END;
    SELECT @PctPolitica = PorcentajeAplicado, @Pagado = MontoPagado FROM res.fn_CalculoCancelacion(@IdReserva, @FechaCalculo);
    IF @PorcentajePenalizacion >= @PctPolitica
    BEGIN
        SET @msg = CONCAT(N'La política aplica ', FORMAT(@PctPolitica, '0.##'), N' %% de penalización: la excepción debe ser menor. ',
                          N'Para cancelar según la política use la cancelación normal.');
        THROW 50275, @msg, 1;
    END
    SET @Datos = (SELECT @IdReserva AS IdReserva, @PorcentajePenalizacion AS PorcentajePenalizacion,
                         @PctPolitica AS PorcentajePolitica, @Pagado AS MontoPagado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Cancelar ', @Codigo, ' con ', FORMAT(@PorcentajePenalizacion, '0.##'), ' % de penalización (la política aplica ',
                          FORMAT(@PctPolitica, '0.##'), ' %)');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CANCELACION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Pago_Procesar ON res.Pago AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF EXISTS (SELECT 1 FROM deleted) AND (UPDATE(Monto) OR UPDATE(IdReserva) OR UPDATE(TipoMovimiento) OR UPDATE(Metodo))
        THROW 50090, N'Un pago no se modifica: se anula y se registra uno nuevo.', 1;
    IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdPago = i.IdPago WHERE d.Anulado = 1 AND i.Anulado = 0)
        THROW 50091, N'Un pago anulado no puede reactivarse.', 1;
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento <> 'REEMBOLSO' AND r.Estado IN ('CANCELADA','EXPIRADA','NO_SHOW'))
        THROW 50092, N'No se reciben pagos en una reservación cancelada, expirada o no presentada.', 1;

    DECLARE @Res TABLE (IdReserva INT PRIMARY KEY);
    INSERT @Res SELECT DISTINCT IdReserva FROM inserted;

    IF EXISTS (SELECT 1 FROM @Res x
               CROSS APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                            FROM res.Pago p WHERE p.IdReserva = x.IdReserva AND p.Anulado = 0) s
               WHERE s.Neto < 0)
        THROW 50093, N'El reembolso supera el monto pagado.', 1;

    UPDATE r SET MontoPagado = ISNULL(s.Neto, 0)
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    OUTER APPLY (SELECT SUM(IIF(p.TipoMovimiento = 'REEMBOLSO', -p.Monto, p.Monto)) AS Neto
                 FROM res.Pago p WHERE p.IdReserva = r.IdReserva AND p.Anulado = 0) s;

    -- Abono mínimo (PCT_ABONO_MINIMO del total), salvo que el pago cancele el saldo
    IF NOT EXISTS (SELECT 1 FROM deleted) AND EXISTS (
               SELECT 1 FROM inserted i JOIN res.Reserva r ON r.IdReserva = i.IdReserva
               WHERE i.TipoMovimiento = 'ABONO' AND r.MontoPagado < r.Total
                 AND i.Monto < ROUND(r.Total * dbo.fn_Param('PCT_ABONO_MINIMO') / 100, 2))
        THROW 50160, N'El abono es menor al mínimo permitido (parámetro PCT_ABONO_MINIMO) y no cancela el saldo.', 1;

    -- Lo pagado se aplica a las cuotas del plan de abonos en orden
    UPDATE a SET MontoPagado = d.Pagado,
                 Estado    = CASE WHEN d.Pagado >= a.MontoProgramado THEN 'PAGADO'
                                  WHEN a.FechaLimite < SYSDATETIME() THEN 'VENCIDO' ELSE 'PENDIENTE' END,
                 FechaPago = CASE WHEN d.Pagado >= a.MontoProgramado THEN ISNULL(a.FechaPago, SYSDATETIME()) END
    FROM @Res x
    JOIN res.Reserva r ON r.IdReserva = x.IdReserva AND r.Estado IN ('PENDIENTE','CONFIRMADA','CHECKIN','CHECKOUT')
    CROSS APPLY res.fn_DistribucionAbonos(x.IdReserva) d
    JOIN res.Abono a ON a.IdAbono = d.IdAbono;

    -- Anticipo cubierto -> CONFIRMADA (la habitación deja de expirar)
    DECLARE @Conf TABLE (IdReserva INT);
    UPDATE r SET Estado = 'CONFIRMADA', FechaExpiracion = NULL, FechaModificacion = SYSDATETIME()
    OUTPUT inserted.IdReserva INTO @Conf
    FROM res.Reserva r JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE r.Estado = 'PENDIENTE' AND r.MontoPagado >= r.AnticipoRequerido;

    INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
    SELECT pe.Correo, CONCAT(N'Reserva ', r.CodigoReserva, N' confirmada'),
           CONCAT(N'Recibimos su anticipo. Su reserva del ', CONVERT(CHAR(10), r.FechaEntrada, 103), N' al ',
                  CONVERT(CHAR(10), r.FechaSalida, 103), N' está confirmada. Saldo pendiente: ', dbo.fn_Colones(r.SaldoTotal), N'.'),
           'RESERVA_CONFIRMADA', r.IdReserva
    FROM @Conf k JOIN res.Reserva r ON r.IdReserva = k.IdReserva JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente;

    -- Comprobante cubierto -> PAGADA (las notas de crédito no se pagan)
    UPDATE f SET Estado = 'PAGADA'
    FROM fac.Factura f JOIN res.Reserva r ON r.IdReserva = f.IdReserva JOIN @Res x ON x.IdReserva = r.IdReserva
    WHERE f.Estado = 'EMITIDA' AND f.TipoDocumento <> 'NC' AND r.MontoPagado >= f.Total;

    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'res.Pago', IIF(d.IdPago IS NULL, 'INSERT', 'UPDATE'), i.IdPago,
           CASE WHEN d.IdPago IS NOT NULL THEN (SELECT d.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.IdReserva, i.TipoMovimiento, i.Metodo, i.Monto, i.Anulado FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdPago = i.IdPago;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_CancelarReserva
    @IdReserva INT, @Motivo VARCHAR(300), @IdUsuario INT = NULL, @IdClienteSolicitante INT = NULL,
    @MetodoReembolso VARCHAR(15) = 'TRANSFERENCIA', @IdSolicitudAprobacion INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Ahora DATETIME2(0) = SYSDATETIME(), @Estado VARCHAR(12), @IdCliente INT, @IdFactura INT,
            @Retenido DECIMAL(12,2), @Desc VARCHAR(200), @PctExc DECIMAL(5,2);
    DECLARE @Calc TABLE (HorasAntelacion INT, IdPolitica INT, Politica NVARCHAR(2000), PorcentajePenalizacion DECIMAL(5,2),
                         EsFrecuente BIT, PorcentajeAplicado DECIMAL(5,2), MontoPagado DECIMAL(12,2),
                         MontoRetenido DECIMAL(12,2), MontoReembolso DECIMAL(12,2));
    IF @IdClienteSolicitante IS NULL EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'A';
    IF @IdSolicitudAprobacion IS NOT NULL AND @IdClienteSolicitante IS NOT NULL THROW 50101, N'No autorizado.', 1;
    BEGIN TRY
        BEGIN TRAN;
        SELECT @Estado = Estado, @IdCliente = IdCliente FROM res.Reserva WITH (UPDLOCK, HOLDLOCK) WHERE IdReserva = @IdReserva;
        IF NULLIF(LTRIM(RTRIM(@Motivo)), '') IS NULL THROW 50301, N'Indique el motivo de la cancelación.', 1;
        IF @MetodoReembolso NOT IN ('EFECTIVO','TARJETA','TRANSFERENCIA','SINPE') THROW 50274, N'Método de devolución inválido.', 1;
        IF EXISTS (SELECT 1 FROM res.Reserva WHERE IdReserva = @IdReserva AND VersionPoliticaCancelacion = 2)
            SET @Ahora = SYSUTCDATETIME();
        IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
        IF @IdClienteSolicitante IS NOT NULL AND @IdClienteSolicitante <> @IdCliente THROW 50101, N'No autorizado.', 1;
        IF @Estado = 'CHECKIN' THROW 50031, N'El huésped ya ingresó: no se cancela, se hace check-out.', 1;
        IF @Estado NOT IN ('PENDIENTE','CONFIRMADA') THROW 50032, N'La reservación ya está cerrada o cancelada.', 1;

        INSERT @Calc SELECT HorasAntelacion, IdPolitica, Politica, PorcentajePenalizacion, EsFrecuente, PorcentajeAplicado,
                            MontoPagado, MontoRetenido, MontoReembolso
                     FROM res.fn_CalculoCancelacion(@IdReserva, @Ahora);

        -- 012 (inicio)
        IF @IdSolicitudAprobacion IS NOT NULL
        BEGIN
            SELECT @PctExc = CAST(JSON_VALUE(Datos, '$.PorcentajePenalizacion') AS DECIMAL(5,2))
            FROM adm.SolicitudAprobacion
            WHERE IdSolicitud = @IdSolicitudAprobacion AND Tipo = 'CANCELACION_EXCEPCIONAL' AND IdEntidad = @IdReserva
              AND Estado = 'APROBADA' AND FechaEjecucion IS NULL;
            IF @PctExc IS NULL THROW 50278, N'La aprobación indicada no corresponde a esta cancelación o ya se usó.', 1;
            UPDATE @Calc SET PorcentajeAplicado = @PctExc,
                             MontoRetenido = ROUND(MontoPagado * @PctExc / 100, 2),
                             MontoReembolso = MontoPagado - ROUND(MontoPagado * @PctExc / 100, 2)
            WHERE @PctExc < PorcentajeAplicado;
        END
        -- 012 (fin)

        INSERT res.Cancelacion(IdReserva, FechaCancelacion, HorasAntelacion, IdPolitica, PorcentajePolitica, EraClienteFrecuente,
                               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, Motivo, CanceladoPor)
        SELECT @IdReserva, @Ahora, HorasAntelacion, IdPolitica, PorcentajePenalizacion, EsFrecuente,
               PorcentajeAplicado, MontoPagado, MontoRetenido, MontoReembolso, @Motivo, @IdUsuario
        FROM @Calc;

        UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA' WHERE IdReserva = @IdReserva AND Estado = 'ACTIVA';
        UPDATE res.Reserva SET Estado = 'CANCELADA', FechaModificacion = @Ahora WHERE IdReserva = @IdReserva;
        UPDATE res.Abono SET Estado = 'ANULADO' WHERE IdReserva = @IdReserva AND Estado IN ('PENDIENTE','VENCIDO');

        INSERT res.DevolucionCancelacion(IdCancelacion, MaximoReembolsable, Metodo)
        SELECT c.IdCancelacion, k.MontoReembolso, @MetodoReembolso
        FROM res.Cancelacion c CROSS JOIN @Calc k
        WHERE c.IdReserva = @IdReserva AND k.MontoReembolso > 0;
        INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosNuevos, IdUsuario)
        SELECT 'res.DevolucionCancelacion', 'INSERT', d.IdDevolucion,
            (SELECT @IdReserva AS IdReserva, d.MaximoReembolsable, d.Estado, 'REGISTRO_INTERNO' AS Naturaleza
             FOR JSON PATH, WITHOUT_ARRAY_WRAPPER), @IdUsuario
        FROM res.DevolucionCancelacion d JOIN res.Cancelacion c ON c.IdCancelacion = d.IdCancelacion
        WHERE c.IdReserva = @IdReserva;

        -- Lo retenido se factura como penalización (ya está pagado con el anticipo)
        SELECT @Retenido = MontoRetenido,
               @Desc = CONCAT('Penalización por cancelación (', PorcentajeAplicado, '% del monto pagado)')
        FROM @Calc;
        IF @Retenido > 0
            EXEC fac.sp_FacturarPenalizacion @IdReserva, @Retenido, @Desc, @IdUsuario, @IdFactura OUTPUT;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cancelación de la reserva ', r.CodigoReserva),
               CONCAT(N'Su reserva ', r.CodigoReserva, N' fue cancelada con ', k.HorasAntelacion, N' horas de anticipación. ',
                      N'Monto pagado: ', dbo.fn_Colones(k.MontoPagado), N'. Penalización: ', k.PorcentajeAplicado, N'% (',
                      dbo.fn_Colones(k.MontoRetenido), N'). Devolución pendiente de registro interno: ', dbo.fn_Colones(k.MontoReembolso), N'.',
                      IIF(k.EsFrecuente = 1 AND COALESCE(r.VersionPoliticaCancelacion, 1) = 1,
                          N' Se aplicó el beneficio de cliente frecuente de la política histórica.', N'')),
               'RESERVA_CANCELADA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente CROSS JOIN @Calc k
        WHERE r.IdReserva = @IdReserva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
    SELECT k.*, COALESCE(r.VersionPoliticaCancelacion, 1) AS VersionPolitica, r.Total AS TotalReserva,
           p.TotalRecibido, p.DevolucionesAnteriores, k.MontoReembolso AS MaximoReembolsable,
           CASE WHEN k.MontoReembolso > 0 THEN 'PENDIENTE' ELSE 'SIN_DEVOLUCION' END AS EstadoDevolucion
    FROM @Calc k CROSS JOIN res.Reserva r
    OUTER APPLY (SELECT SUM(CASE WHEN TipoMovimiento <> 'REEMBOLSO' THEN Monto ELSE 0 END) AS TotalRecibido,
                        SUM(CASE WHEN TipoMovimiento = 'REEMBOLSO' THEN Monto ELSE 0 END) AS DevolucionesAnteriores
                 FROM res.Pago WHERE IdReserva = @IdReserva AND Anulado = 0) p
    WHERE r.IdReserva = @IdReserva;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Cambio de habitación (antes o durante la estadía). Sin @IdHabitacionNueva se asigna automáticamente
CREATE OR ALTER PROCEDURE res.sp_CambiarHabitacion
    @IdReservaHabitacion INT, @IdHabitacionNueva INT = NULL, @Adultos TINYINT = NULL, @Ninos TINYINT = NULL,
    @Motivo VARCHAR(200), @IdUsuario INT = NULL
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @IdReserva INT, @EstadoRes VARCHAR(12), @Desde DATE, @Hasta DATE, @IdHabAnt INT, @IdTipoAnt INT,
            @Ad INT, @Ni INT, @Efectiva DATE, @Hoy DATE = CAST(SYSDATETIME() AS DATE), @TotalAntes DECIMAL(12,2), @Nueva INT;
    BEGIN TRY
        BEGIN TRAN;
        EXEC res.sp_BloquearDisponibilidad;
        SELECT @IdReserva = lin.IdReserva, @EstadoRes = r.Estado, @Desde = lin.FechaDesde, @Hasta = lin.FechaHasta,
               @IdHabAnt = lin.IdHabitacion, @IdTipoAnt = h.IdTipoHabitacion,
               @Ad = ISNULL(@Adultos, lin.Adultos), @Ni = ISNULL(@Ninos, lin.Ninos), @TotalAntes = r.Total
        FROM res.ReservaHabitacion lin
        JOIN res.Reserva r    ON r.IdReserva = lin.IdReserva
        JOIN hab.Habitacion h ON h.IdHabitacion = lin.IdHabitacion
        WHERE lin.IdReservaHabitacion = @IdReservaHabitacion AND lin.Estado = 'ACTIVA';
        IF @IdReserva IS NULL THROW 50020, N'La línea de reservación no existe o no está activa.', 1;
        IF @EstadoRes NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
        SET @Efectiva = IIF(@EstadoRes = 'CHECKIN' AND @Hoy > @Desde, @Hoy, @Desde);
        IF @Efectiva >= @Hasta THROW 50024, N'La estadía en esa habitación ya terminó.', 1;
        IF @IdHabitacionNueva = @IdHabAnt THROW 50025, N'La habitación nueva debe ser distinta a la actual.', 1;

        IF @IdHabitacionNueva IS NOT NULL
        BEGIN
            IF res.fn_HabitacionDisponible(@IdHabitacionNueva, @Efectiva, @Hasta, NULL) = 0
                THROW 50011, N'La habitación seleccionada no está disponible para esas fechas.', 1;
        END
        ELSE
        BEGIN
            SELECT TOP (1) @IdHabitacionNueva = h.IdHabitacion
            FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
            WHERE h.Activa = 1 AND t.Activo = 1 AND h.IdHabitacion <> @IdHabAnt AND t.CapacidadMaxima >= @Ad + @Ni
              AND (@EstadoRes <> 'CHECKIN' OR h.Estado = 'DISPONIBLE')
              AND res.fn_HabitacionDisponible(h.IdHabitacion, @Efectiva, @Hasta, NULL) = 1
            ORDER BY IIF(t.IdTipoHabitacion = @IdTipoAnt, 0, 1), t.CapacidadMaxima, t.PrecioNoche, h.IdHabitacion;
            IF @IdHabitacionNueva IS NULL THROW 50010, N'No hay habitaciones disponibles para el cambio (hotel lleno).', 1;
        END
        IF @EstadoRes = 'CHECKIN' AND EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdHabitacion = @IdHabitacionNueva AND Estado <> 'DISPONIBLE')
            THROW 50026, N'La habitación nueva no está lista (ocupada, en limpieza o mantenimiento).', 1;

        IF @Efectiva = @Desde
            UPDATE res.ReservaHabitacion SET Estado = 'CANCELADA', MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;
        ELSE
            UPDATE res.ReservaHabitacion SET Estado = 'CAMBIADA', FechaHasta = @Efectiva, MotivoCambio = @Motivo WHERE IdReservaHabitacion = @IdReservaHabitacion;

        INSERT res.ReservaHabitacion(IdReserva, IdHabitacion, FechaDesde, FechaHasta, Adultos, Ninos, CapacidadBase,
                                     PrecioNoche, PrecioPersonaExtra, IdReservaHabitacionOrigen, MotivoCambio)
        SELECT @IdReserva, h.IdHabitacion, @Efectiva, @Hasta, @Ad, @Ni, t.CapacidadBase, t.PrecioNoche, t.PrecioPersonaExtra,
               @IdReservaHabitacion, @Motivo
        FROM hab.Habitacion h JOIN hab.TipoHabitacion t ON t.IdTipoHabitacion = h.IdTipoHabitacion
        WHERE h.IdHabitacion = @IdHabitacionNueva;
        SET @Nueva = SCOPE_IDENTITY();
        EXEC res.sp_GenerarNoches @Nueva;                  -- tarifa del tipo nuevo con el % de temporada ya pactado

        -- Las tarjetas/QR de la habitación anterior dejan de abrir
        UPDATE hab.TarjetaHabitacion SET Estado = 'REVOCADA', FechaRevocacion = SYSDATETIME()
        WHERE IdReservaHabitacion = @IdReservaHabitacion AND Estado = 'ACTIVA';
        IF @EstadoRes = 'CHECKIN'
        BEGIN
            UPDATE hab.Habitacion SET Estado = 'LIMPIEZA' WHERE IdHabitacion = @IdHabAnt;
            UPDATE hab.Habitacion SET Estado = 'OCUPADA'  WHERE IdHabitacion = @IdHabitacionNueva;
        END
        EXEC res.sp_RecalcularReserva @IdReserva;

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT pe.Correo, CONCAT(N'Cambio en su reserva ', r.CodigoReserva),
               CONCAT(N'Su habitación fue cambiada a la ', h.Codigo, N' desde el ', CONVERT(CHAR(10), @Efectiva, 103),
                      N'. Nuevo total: ', dbo.fn_Colones(r.Total), N'.'), 'CAMBIO_RESERVA', r.IdReserva
        FROM res.Reserva r JOIN dbo.Persona pe ON pe.IdPersona = r.IdCliente
        CROSS JOIN hab.Habitacion h WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH

    SELECT r.CodigoReserva, h.Codigo AS HabitacionNueva, @TotalAntes AS TotalAnterior, r.Total AS TotalNuevo,
           r.Total - @TotalAntes AS Diferencia, r.AnticipoRequerido, r.MontoPagado,
           r.SaldoAnticipo AS AnticipoAdicionalPorPagar, r.SaldoTotal
    FROM res.Reserva r CROSS JOIN hab.Habitacion h
    WHERE r.IdReserva = @IdReserva AND h.IdHabitacion = @IdHabitacionNueva;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_MantenimientoReservas @Silencioso BIT=0 AS
BEGIN
 SET NOCOUNT ON; SET XACT_ABORT ON;
 DECLARE @Af TABLE(IdReserva INT PRIMARY KEY,NuevoEstado VARCHAR(12) COLLATE DATABASE_DEFAULT);
 DECLARE @Venc TABLE(IdAbono INT PRIMARY KEY);
 DECLARE @tc INT=@@TRANCOUNT;
 BEGIN TRY
  IF @tc=0 BEGIN TRANSACTION;
  EXEC res.sp_BloquearDisponibilidad;
  UPDATE res.Reserva SET Estado='EXPIRADA',FechaModificacion=SYSDATETIME() OUTPUT inserted.IdReserva,inserted.Estado INTO @Af WHERE Estado='PENDIENTE' AND FechaExpiracion<SYSDATETIME();
  UPDATE l SET Estado='CANCELADA' FROM res.ReservaHabitacion l JOIN @Af a ON a.IdReserva=l.IdReserva WHERE l.Estado='ACTIVA';
  UPDATE ab SET Estado='ANULADO' FROM res.Abono ab JOIN @Af a ON a.IdReserva=ab.IdReserva WHERE ab.Estado IN('PENDIENTE','VENCIDO');
  -- Una lectura de disponibilidad ya no confirma ausencias ni emite penalizaciones históricas.
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Reserva ',r.CodigoReserva,N' expirada'),N'Su reservación expiró porque no se recibió el anticipo a tiempo. Las habitaciones fueron liberadas.',
   'RESERVA_EXPIRADA',r.IdReserva FROM @Af a JOIN res.Reserva r ON r.IdReserva=a.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  UPDATE ab SET Estado='VENCIDO' OUTPUT inserted.IdAbono INTO @Venc FROM res.Abono ab JOIN res.Reserva r ON r.IdReserva=ab.IdReserva
   WHERE ab.Estado='PENDIENTE' AND ab.FechaLimite<SYSDATETIME() AND r.Estado IN('CONFIRMADA','CHECKIN');
  INSERT dbo.ColaCorreo(Destinatario,Asunto,Cuerpo,Tipo,IdReferencia)
   SELECT pe.Correo,CONCAT(N'Abono vencido de la reserva ',r.CodigoReserva),
   CONCAT(N'El abono #',ab.Numero,N' por ',dbo.fn_Colones(ab.SaldoPendiente),N' venció el ',FORMAT(ab.FechaLimite,'dd/MM/yyyy HH:mm'),N'. Saldo total pendiente: ',dbo.fn_Colones(r.SaldoTotal),N'.'),
   'ABONO_VENCIDO',ab.IdAbono FROM @Venc v JOIN res.Abono ab ON ab.IdAbono=v.IdAbono JOIN res.Reserva r ON r.IdReserva=ab.IdReserva JOIN dbo.Persona pe ON pe.IdPersona=r.IdCliente;
  IF @tc=0 COMMIT;
 END TRY BEGIN CATCH IF @@TRANCOUNT>0 ROLLBACK; THROW; END CATCH;
 IF @Silencioso=0 SELECT NuevoEstado,COUNT(*) Cantidad FROM @Af GROUP BY NuevoEstado;
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- ---------- Facturación electrónica ----------
CREATE OR ALTER TRIGGER fac.trg_Factura_Control ON fac.Factura AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;
    IF NOT EXISTS (SELECT 1 FROM deleted)
    BEGIN
        IF EXISTS (SELECT 1 FROM inserted WHERE Estado <> 'EMITIDA' OR EstadoHacienda <> 'PENDIENTE')
            THROW 50063, N'Todo comprobante nuevo se emite en estado EMITIDA y PENDIENTE de envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN fac.Factura o ON o.IdFactura = i.IdFacturaReferencia
                   WHERE i.TipoDocumento = 'NC'
                     AND (o.TipoDocumento = 'NC' OR o.Estado = 'ANULADA' OR o.IdReserva <> i.IdReserva OR o.Total <> i.Total))
            THROW 50170, N'La nota de crédito debe anular por el total un comprobante vigente de la misma reservación.', 1;
    END
    ELSE
    BEGIN
        IF UPDATE(Subtotal) OR UPDATE(Descuento) OR UPDATE(Impuesto) OR UPDATE(Total) OR UPDATE(IdReserva)
           OR UPDATE(IdCliente) OR UPDATE(FechaEmision) OR UPDATE(TipoFactura) OR UPDATE(TipoDocumento)
           OR UPDATE(Consecutivo) OR UPDATE(Clave) OR UPDATE(CodigoActividad) OR UPDATE(IdFacturaReferencia)
           OR UPDATE(ReceptorNombre) OR UPDATE(ReceptorTipoId) OR UPDATE(ReceptorIdentificacion) OR UPDATE(ReceptorCorreo)
           OR UPDATE(CondicionVenta) OR UPDATE(Moneda) OR UPDATE(TipoCambio)
            THROW 50064, N'Un comprobante emitido es inmutable: solo se paga, se anula con nota de crédito o se registra su envío a Hacienda.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado <> d.Estado AND dbo.fn_TransicionValida('FACTURA', d.Estado, i.Estado) = 0)
            THROW 50065, N'Cambio de estado de factura no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.EstadoHacienda <> d.EstadoHacienda AND dbo.fn_TransicionValida('HACIENDA', d.EstadoHacienda, i.EstadoHacienda) = 0)
            THROW 50173, N'Cambio de estado ante Hacienda no permitido.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE d.EstadoHacienda <> 'PENDIENTE'
                     AND (ISNULL(i.XmlComprobante, 0x) <> ISNULL(d.XmlComprobante, 0x) OR ISNULL(i.MedioPago, '') <> ISNULL(d.MedioPago, '')))
            THROW 50174, N'El XML y el medio de pago de un comprobante ya enviado a Hacienda no se modifican.', 1;
        IF EXISTS (SELECT 1 FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
                   WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA'
                     AND NOT EXISTS (SELECT 1 FROM fac.Factura nc WHERE nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'))
            THROW 50171, N'Un comprobante solo se anula emitiendo su nota de crédito (fac.sp_AnularFactura).', 1;

        -- Anulación: liberar pedidos para refacturar y notificar al cliente por correo
        UPDATE p SET Facturado = 0
        FROM coc.Pedido p
        WHERE p.IdPedido IN (SELECT fd.IdPedido FROM fac.FacturaDetalle fd
                             JOIN inserted i ON i.IdFactura = fd.IdFactura
                             JOIN deleted d  ON d.IdFactura = i.IdFactura
                             WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA');

        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT i.ReceptorCorreo, CONCAT(N'Anulación del comprobante ', i.Consecutivo),
               CONCAT(N'Le informamos que el comprobante ', i.Consecutivo, N' por ', dbo.fn_Colones(i.Total),
                      N' fue anulado el ', FORMAT(i.FechaAnulacion, 'dd/MM/yyyy HH:mm'), N' mediante la nota de crédito ',
                      nc.Consecutivo, N'. Motivo: ', i.MotivoAnulacion),
               'FACTURA_ANULADA', i.IdFactura
        FROM inserted i JOIN deleted d ON d.IdFactura = i.IdFactura
        JOIN fac.Factura nc ON nc.IdFacturaReferencia = i.IdFactura AND nc.TipoDocumento = 'NC'
        WHERE i.Estado = 'ANULADA' AND d.Estado <> 'ANULADA';
    END
    INSERT aud.Bitacora(Tabla, Operacion, IdRegistro, DatosAnteriores, DatosNuevos, IdUsuario)
    SELECT 'fac.Factura', IIF(d.IdFactura IS NULL, 'INSERT', 'UPDATE'), i.IdFactura,
           CASE WHEN d.IdFactura IS NOT NULL THEN (SELECT d.Estado, d.EstadoHacienda FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) END,
           (SELECT i.TipoDocumento, i.Consecutivo, i.Estado, i.EstadoHacienda, i.Total, i.MotivoAnulacion
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER),
           TRY_CAST(SESSION_CONTEXT(N'IdUsuario') AS INT)
    FROM inserted i LEFT JOIN deleted d ON d.IdFactura = i.IdFactura;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE fac.sp_RegistrarEstadoHacienda
    @IdFactura INT, @EstadoHacienda VARCHAR(10), @XmlComprobante VARBINARY(MAX) = NULL, @XmlRespuesta VARBINARY(MAX) = NULL,
    @Mensaje VARCHAR(500) = NULL, @MedioPago CHAR(2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS(SELECT 1 FROM fac.DatosComprobante WHERE IdFactura=@IdFactura AND Modalidad='NORMAL')
        THROW 50329,N'Una factura normal no utiliza el procesamiento electrónico simulado.',1;
    UPDATE fac.Factura
    SET EstadoHacienda         = @EstadoHacienda,
        XmlComprobante         = ISNULL(@XmlComprobante, XmlComprobante),
        MedioPago              = ISNULL(@MedioPago, MedioPago),
        XmlRespuesta           = ISNULL(@XmlRespuesta, XmlRespuesta),
        MensajeHacienda        = ISNULL(@Mensaje, MensajeHacienda),
        FechaEnvioHacienda     = IIF(@EstadoHacienda = 'ENVIADA', SYSDATETIME(), FechaEnvioHacienda),
        FechaRespuestaHacienda = IIF(@EstadoHacienda IN ('ACEPTADA','RECHAZADA'), SYSDATETIME(), FechaRespuestaHacienda)
    WHERE IdFactura = @IdFactura;
    IF @@ROWCOUNT = 0 THROW 50177, N'El comprobante no existe.', 1;
    -- 020: el cliente recibe la respuesta; el XML lo adjunta EnvioCorreosService
    IF @EstadoHacienda IN ('ACEPTADA','RECHAZADA')
        INSERT dbo.ColaCorreo(Destinatario, Asunto, Cuerpo, Tipo, IdReferencia)
        SELECT f.ReceptorCorreo,
               CONCAT(IIF(f.TipoDocumento = 'FE', N'Factura electrónica ', IIF(f.TipoDocumento = 'NC', N'Nota de crédito ', N'Tiquete electrónico ')),
                      f.Consecutivo, IIF(@EstadoHacienda = 'ACEPTADA', N' aceptada', N' rechazada')),
               CONCAT(N'El comprobante ', f.Consecutivo, N' por ', dbo.fn_Colones(f.Total), N' fue ',
                      IIF(@EstadoHacienda = 'ACEPTADA', N'aceptado', N'rechazado'), N' en la validación (simulada). ',
                      ISNULL(f.MensajeHacienda, N''), N' Se adjunta el XML.'),
               'FACTURA_HACIENDA', f.IdFactura
        FROM fac.Factura f WHERE f.IdFactura = @IdFactura AND f.ReceptorCorreo IS NOT NULL;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER res.trg_Reserva_Notificaciones ON res.Reserva AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 -- 020: sin avisos por confirmación, check-in o check-out (los hace la misma Recepción)
 SELECT CONCAT('RESERVA:',i.IdReserva,':',CONVERT(VARCHAR(18),i.RowVer,1)),'RESERVA','MEDIA',
 CASE WHEN d.IdReserva IS NULL THEN N'Nueva reservación'
      WHEN i.Estado<>d.Estado AND i.Estado='CANCELADA' THEN N'Reservación cancelada'
      WHEN i.Estado<>d.Estado AND i.Estado='EXPIRADA' THEN N'Reservación expirada sin anticipo'
      WHEN i.Estado<>d.Estado AND i.Estado='NO_SHOW' THEN N'Reservación no presentada'
      ELSE N'Fechas de reservación cambiadas' END,
 CONCAT(i.CodigoReserva,N' · ',i.Estado),N'Recepción','recepcion','RECEPCION','RESERVA',i.IdReserva
 FROM inserted i LEFT JOIN deleted d ON d.IdReserva=i.IdReserva
 WHERE d.IdReserva IS NULL OR (i.Estado<>d.Estado AND i.Estado IN('CANCELADA','EXPIRADA','NO_SHOW'))
    OR i.FechaEntrada<>d.FechaEntrada OR i.FechaSalida<>d.FechaSalida;
 -- Una llegada reprogramada o atendida deja de producir recordatorios operativos futuros.
 UPDATE n SET FechaCancelacionUtc=SYSUTCDATETIME() FROM adm.Notificacion n JOIN inserted i ON i.IdReserva=n.IdOrigen
 WHERE n.Origen='LLEGADA' AND n.FechaCancelacionUtc IS NULL
 AND (i.Estado NOT IN('PENDIENTE','CONFIRMADA') OR n.ClaveEvento NOT LIKE CONCAT('LLEGADA:',i.IdReserva,':',CONVERT(CHAR(8),i.FechaEntrada,112),':%'));
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER TRIGGER coc.trg_Pedido_Notificaciones ON coc.Pedido AFTER INSERT,UPDATE AS
BEGIN
 SET NOCOUNT ON;
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)), 'PEDIDO',
 IIF(d.IdPedido IS NULL,'IMPORTANTE','MEDIA'),
 CASE WHEN d.IdPedido IS NULL THEN N'Pedido pendiente de aceptación'
      WHEN i.Estado='CANCELADO' AND d.Estado<>'CANCELADO' THEN N'Pedido cancelado' ELSE N'Pedido actualizado' END,
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Cocina','cocina','COCINA','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido
 -- 020: no se avisa cada etapa; sí el pedido nuevo, la cancelación y cambios de notas o lugar
 WHERE d.IdPedido IS NULL OR (i.Estado='CANCELADO' AND d.Estado<>'CANCELADO')
    OR ISNULL(i.Notas,N'')<>ISNULL(d.Notas,N'') OR ISNULL(i.Ubicacion,'')<>ISNULL(d.Ubicacion,'');
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('ENTREGA:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'PEDIDO','MEDIA',N'Pedido listo para entrega',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Servicio','servicio-a-la-habitacion','SERVICIO_HABITACION','PEDIDO',i.IdPedido
 FROM inserted i LEFT JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado='EMPAQUETADO' AND (d.IdPedido IS NULL OR d.Estado<>i.Estado);
 INSERT adm.Notificacion(ClaveEvento,Tipo,Prioridad,Titulo,Descripcion,Departamento,Ruta,Modulo,Origen,IdOrigen)
 SELECT CONCAT('PEDIDO_BAR:',i.IdPedido,':',CONVERT(VARCHAR(18),i.RowVer,1)),'BAR','MEDIA',N'Pedido de bebidas cancelado',
 CONCAT(N'Pedido #',i.IdPedido,N' · ',i.Estado),N'Bar','cocteleria','COCTELERIA','PEDIDO',i.IdPedido
 -- 020: el bar ya recibe las líneas nuevas (trg_DetallePedido_Notificaciones); de las etapas solo importa la cancelación
 FROM inserted i JOIN deleted d ON d.IdPedido=i.IdPedido WHERE i.Estado='CANCELADO' AND d.Estado<>'CANCELADO'
 AND EXISTS(SELECT 1 FROM coc.PedidoDetalle pd JOIN coc.ProductoMenu p ON p.IdProducto=pd.IdProducto JOIN coc.CategoriaMenu c ON c.IdCategoria=p.IdCategoria WHERE pd.IdPedido=i.IdPedido AND c.Area='BAR');
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- 020: mientras haya una solicitud pendiente del mismo dato no se acepta otro cambio (ni del Jefe):
-- si cambiara, la solicitud ya no se podría aprobar (50267)
CREATE OR ALTER PROCEDURE adm.sp_ExigirSinSolicitudPendiente
    @Tipo VARCHAR(30), @Entidad VARCHAR(20), @IdEntidad INT = NULL, @Referencia VARCHAR(50) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @Codigo VARCHAR(10), @msg NVARCHAR(300);
    SELECT TOP (1) @Codigo = CodigoSolicitud FROM adm.SolicitudAprobacion
    WHERE Estado = 'PENDIENTE' AND Tipo = @Tipo AND Entidad = @Entidad
      AND ((@IdEntidad IS NOT NULL AND IdEntidad = @IdEntidad) OR (@IdEntidad IS NULL AND Referencia = @Referencia));
    IF @Codigo IS NOT NULL
    BEGIN
        SET @msg = CONCAT(N'Hay una solicitud pendiente para este cambio (', @Codigo,
                          N'): espere la decisión del Jefe General o cancele la solicitud antes de modificarlo.');
        THROW 50269, @msg, 1;
    END
END;
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Precio de un producto del menú (servicios adicionales, cargos a la habitación, bebidas): misma regla del 15 %
CREATE OR ALTER PROCEDURE coc.sp_SolicitarCambioPrecio
    @IdProducto INT, @Precio DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Anterior DECIMAL(12,2), @Nombre NVARCHAR(80), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'COCINA', 'E';
    SELECT @Anterior = Precio, @Nombre = Nombre FROM coc.ProductoMenu WHERE IdProducto = @IdProducto;
    IF @Anterior IS NULL THROW 50259, N'El producto no existe.', 1;
    IF @Precio = @Anterior RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1 OR adm.fn_RequiereAprobacionPrecio(@Anterior, @Precio) = 0 RETURN;
    SET @Datos = (SELECT @IdProducto AS IdProducto, @Precio AS Precio, @Anterior AS PrecioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Precio de ', @Nombre, ': CRC ', FORMAT(@Anterior, 'N2', 'es-CR'), ' -> ', FORMAT(@Precio, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de precio registrado en Restaurante.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_PRECIO_PRODUCTO', 'PRODUCTO', @IdProducto, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Tarifa del tipo de habitación: más de PCT_CAMBIO_TARIFA_APROBACION (15 %) en el precio por noche o por persona extra
-- requiere aprobación, salvo que lo haga el Jefe General. Devuelve NULL cuando el cambio se puede guardar directamente
CREATE OR ALTER PROCEDURE hab.sp_SolicitarCambioTarifa
    @IdTipoHabitacion INT, @PrecioNoche DECIMAL(12,2), @PrecioPersonaExtra DECIMAL(12,2), @Motivo VARCHAR(500) = NULL,
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @NocheAnt DECIMAL(12,2), @ExtraAnt DECIMAL(12,2), @Nombre NVARCHAR(60), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'HABITACIONES', 'E';
    SELECT @NocheAnt = PrecioNoche, @ExtraAnt = PrecioPersonaExtra, @Nombre = Nombre FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion;
    IF @NocheAnt IS NULL THROW 50280, N'El tipo de habitación no existe.', 1;
    IF @PrecioNoche = @NocheAnt AND @PrecioPersonaExtra = @ExtraAnt RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1
       OR (adm.fn_RequiereAprobacionPrecio(@NocheAnt, @PrecioNoche) = 0 AND adm.fn_RequiereAprobacionPrecio(@ExtraAnt, @PrecioPersonaExtra) = 0)
        RETURN;
    SET @Datos = (SELECT @IdTipoHabitacion AS IdTipoHabitacion, @PrecioNoche AS PrecioNoche, @PrecioPersonaExtra AS PrecioPersonaExtra,
                         @NocheAnt AS PrecioNocheAnterior, @ExtraAnt AS PrecioPersonaExtraAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Tarifa de ', @Nombre, ': noche CRC ', FORMAT(@NocheAnt, 'N2', 'es-CR'), ' -> ', FORMAT(@PrecioNoche, 'N2', 'es-CR'),
                               '; persona extra CRC ', FORMAT(@ExtraAnt, 'N2', 'es-CR'), ' -> ', FORMAT(@PrecioPersonaExtra, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio de tarifa registrado en Habitaciones.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_TARIFA_HABITACION', 'TIPO_HABITACION', @IdTipoHabitacion, NULL, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Salario: si cambia y quien lo pide no es el Jefe General, crea la solicitud; si no, devuelve NULL
-- (el backend guarda entonces el cambio normalmente)
CREATE OR ALTER PROCEDURE rh.sp_SolicitarCambioSalario
    @IdEmpleado INT, @TipoSalario VARCHAR(10), @MontoSalario DECIMAL(12,2), @Motivo VARCHAR(500) = NULL, @IdUsuario INT,
    @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @TipoAnt VARCHAR(10), @MontoAnt DECIMAL(12,2), @Nombre VARCHAR(170), @Datos VARCHAR(MAX), @Resumen VARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'PLANILLA', 'E';
    SELECT @TipoAnt = e.TipoSalario, @MontoAnt = e.MontoSalario, @Nombre = CONCAT(p.Nombre, ' ', p.Apellidos)
    FROM rh.Empleado e JOIN dbo.Persona p ON p.IdPersona = e.IdEmpleado WHERE e.IdEmpleado = @IdEmpleado;
    IF @TipoAnt IS NULL THROW 50272, N'El empleado no existe.', 1;
    IF @TipoSalario NOT IN ('MENSUAL','POR_HORA') OR @MontoSalario IS NULL OR @MontoSalario <= 0
        THROW 50271, N'El salario indicado no es válido.', 1;
    IF @TipoSalario = @TipoAnt AND @MontoSalario = @MontoAnt RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado;   -- 020
    IF adm.fn_EsJefe(@IdUsuario) = 1 RETURN;
    SET @Datos = (SELECT @IdEmpleado AS IdEmpleado, @TipoSalario AS TipoSalario, @MontoSalario AS MontoSalario,
                         @TipoAnt AS TipoSalarioAnterior, @MontoAnt AS MontoSalarioAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = LEFT(CONCAT('Salario de ', @Nombre, ': ', @TipoAnt, ' CRC ', FORMAT(@MontoAnt, 'N2', 'es-CR'), ' -> ', @TipoSalario, ' CRC ',
                               FORMAT(@MontoSalario, 'N2', 'es-CR')), 300);
    SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Modificación de salario registrada en Empleados.');
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'CAMBIO_SALARIO', 'EMPLEADO', @IdEmpleado, NULL, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Parámetro no sensible (o cambiado por el Jefe General): se guarda y @IdSolicitud queda NULL.
-- Parámetro sensible cambiado por otro usuario: se crea la solicitud y el valor no cambia todavía
CREATE OR ALTER PROCEDURE adm.sp_ActualizarParametro
    @Clave VARCHAR(50), @Valor DECIMAL(18,4), @Motivo VARCHAR(500) = NULL, @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Actual DECIMAL(18,4), @Sensible BIT, @Min DECIMAL(18,4), @Max DECIMAL(18,4), @Datos VARCHAR(MAX),
            @Resumen VARCHAR(300), @msg NVARCHAR(300);
    SET @IdSolicitud = NULL;
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'CONFIGURACION', 'E';
    SELECT @Actual = Valor, @Sensible = Sensible, @Min = ValorMinimo, @Max = ValorMaximo FROM dbo.Parametro WHERE Clave = @Clave;
    IF @Actual IS NULL THROW 50283, N'El parámetro no existe.', 1;
    IF @Valor IS NULL OR @Valor < 0 OR (@Min IS NOT NULL AND @Valor < @Min) OR (@Max IS NOT NULL AND @Valor > @Max)
    BEGIN
        SET @msg = CONCAT(N'Valor fuera de rango para ', @Clave,
                          IIF(@Min IS NULL, N'', CONCAT(N' (mínimo ', FORMAT(@Min, '0.####'), N')')),
                          IIF(@Max IS NULL, N'', CONCAT(N' (máximo ', FORMAT(@Max, '0.####'), N')')), N'.');
        THROW 50284, @msg, 1;
    END
    IF @Valor = @Actual RETURN;
    EXEC adm.sp_ExigirSinSolicitudPendiente 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave;   -- 020
    BEGIN TRY
        BEGIN TRAN;
        IF @Sensible = 1 AND adm.fn_EsJefe(@IdUsuario) = 0
        BEGIN
            SET @Datos = (SELECT @Clave AS Clave, @Valor AS Valor, @Actual AS ValorAnterior FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
            SET @Resumen = CONCAT('Parámetro ', @Clave, ': ', FORMAT(@Actual, '0.####'), ' -> ', FORMAT(@Valor, '0.####'));
            SET @Motivo = ISNULL(NULLIF(LTRIM(RTRIM(@Motivo)), ''), 'Cambio registrado en Configuración general.');
            EXEC adm.sp_CrearSolicitud 'CAMBIO_PARAMETRO', 'PARAMETRO', NULL, @Clave, @Resumen, @Datos, @Motivo, @IdUsuario, 0, @IdSolicitud OUTPUT;
        END
        ELSE
            UPDATE dbo.Parametro SET Valor = @Valor WHERE Clave = @Clave;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- ---------- Planilla ----------
-- Baja del empleado: pierde los roles del sistema y sus sesiones. Si no le queda ningún rol (no es cliente), el usuario se desactiva
CREATE OR ALTER TRIGGER rh.trg_Empleado_Validar ON rh.Empleado AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted) AND UPDATE(IdEmpleado)
        THROW 50120, N'Un empleado no puede pasar a otra persona.', 1;
    DECLARE @Baja TABLE (IdUsuario INT PRIMARY KEY);
    INSERT @Baja
    SELECT i.IdEmpleado FROM inserted i LEFT JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
    WHERE i.Activo = 0 AND (d.IdEmpleado IS NULL OR d.Activo = 1)
      AND EXISTS (SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario = i.IdEmpleado);
    -- 020: reingreso: vuelve el rol de su puesto y el usuario queda activo y sin bloqueo
    DECLARE @Alta TABLE (IdUsuario INT PRIMARY KEY, IdRol INT NULL);
    INSERT @Alta
    SELECT i.IdEmpleado, pu.IdRol FROM inserted i JOIN deleted d ON d.IdEmpleado = i.IdEmpleado
    JOIN rh.Puesto pu ON pu.IdPuesto = i.IdPuesto
    WHERE i.Activo = 1 AND d.Activo = 0 AND EXISTS (SELECT 1 FROM seg.Usuario u WHERE u.IdUsuario = i.IdEmpleado);
    IF EXISTS (SELECT 1 FROM @Alta)
    BEGIN
        INSERT seg.UsuarioRol(IdUsuario, IdRol)
        SELECT a.IdUsuario, a.IdRol FROM @Alta a JOIN seg.Rol r ON r.IdRol = a.IdRol AND r.Activo = 1 AND r.Ambito = 'SISTEMA'
        WHERE NOT EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = a.IdUsuario AND ur.IdRol = a.IdRol);
        UPDATE u SET Activo = 1, IntentosFallidos = 0, BloqueadoHasta = NULL, SecurityStamp = NEWID()
        FROM seg.Usuario u JOIN @Alta a ON a.IdUsuario = u.IdUsuario
        WHERE EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = u.IdUsuario);
    END
    IF NOT EXISTS (SELECT 1 FROM @Baja) RETURN;
    DELETE ur FROM seg.UsuarioRol ur
    JOIN seg.Rol r  ON r.IdRol = ur.IdRol
    JOIN @Baja b    ON b.IdUsuario = ur.IdUsuario
    WHERE r.Ambito = 'SISTEMA';
    UPDATE t SET FechaRevocacion = SYSDATETIME()
    FROM seg.RefreshToken t JOIN @Baja b ON b.IdUsuario = t.IdUsuario WHERE t.FechaRevocacion IS NULL;
    UPDATE u SET SecurityStamp = NEWID(),
                 Activo = CASE WHEN EXISTS (SELECT 1 FROM seg.UsuarioRol ur WHERE ur.IdUsuario = u.IdUsuario) THEN u.Activo ELSE 0 END
    FROM seg.Usuario u JOIN @Baja b ON b.IdUsuario = u.IdUsuario;
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
-- Descuento a la medida (fuera del catálogo): siempre pasa por el Jefe General
CREATE OR ALTER PROCEDURE res.sp_SolicitarDescuentoExtraordinario
    @IdReserva INT, @Tipo VARCHAR(10), @Valor DECIMAL(12,2), @AplicaA VARCHAR(19) = 'HOSPEDAJE', @Motivo VARCHAR(500),
    @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Estado VARCHAR(12), @Sub DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300),
            @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'RESERVAS', 'E';
    IF @Tipo NOT IN ('PORCENTAJE','MONTO') OR @AplicaA NOT IN ('HOSPEDAJE','TODO','SERVICIO_HABITACION')
        THROW 50270, N'Tipo de descuento inválido (PORCENTAJE o MONTO; aplica a HOSPEDAJE, TODO o SERVICIO_HABITACION).', 1;
    IF @Valor IS NULL OR @Valor <= 0 OR (@Tipo = 'PORCENTAJE' AND @Valor > 100)
        THROW 50271, N'El valor del descuento no es válido.', 1;
    SELECT @Codigo = CodigoReserva, @Estado = Estado, @Sub = Subtotal FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Estado IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Estado NOT IN ('PENDIENTE','CONFIRMADA','CHECKIN') THROW 50021, N'La reservación no admite cambios en su estado actual.', 1;
    IF @Tipo = 'MONTO' AND @AplicaA = 'HOSPEDAJE' AND @Valor > @Sub THROW 50271, N'El descuento no puede superar el monto del hospedaje.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Tipo AS Tipo, @Valor AS Valor, @AplicaA AS AplicaA FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Descuento extraordinario de ', IIF(@Tipo = 'PORCENTAJE', CONCAT(FORMAT(@Valor, '0.##'), ' %'),
                          CONCAT('CRC ', FORMAT(@Valor, 'N2', 'es-CR'))), ' en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DESCUENTO_EXTRAORDINARIO', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
CREATE OR ALTER PROCEDURE res.sp_SolicitarDevolucionExcepcional
    @IdReserva INT, @Monto DECIMAL(12,2), @Metodo VARCHAR(15), @Motivo VARCHAR(500), @IdUsuario INT, @IdSolicitud INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON; SET XACT_ABORT ON;
    DECLARE @Codigo VARCHAR(12), @Pagado DECIMAL(12,2), @Datos VARCHAR(MAX), @Resumen VARCHAR(300), @Jefe BIT = adm.fn_EsJefe(@IdUsuario);
    EXEC seg.sp_ExigirPermiso @IdUsuario, 'FACTURACION', 'A';
    IF EXISTS (SELECT 1 FROM res.Cancelacion WHERE IdReserva = @IdReserva)
        THROW 50309, N'La devolución de una cancelación se procesa por su saldo pendiente; no se aumenta por excepción.', 1;
    IF @Metodo NOT IN ('SINPE','TRANSFERENCIA','TARJETA','EFECTIVO') THROW 50274, N'Método de devolución inválido.', 1;
    IF @Monto IS NULL OR @Monto <= 0 THROW 50276, N'El monto de la devolución debe ser mayor a cero.', 1;
    SELECT @Codigo = CodigoReserva, @Pagado = MontoPagado FROM res.Reserva WHERE IdReserva = @IdReserva;
    IF @Codigo IS NULL THROW 50030, N'La reservación no existe.', 1;
    IF @Monto > @Pagado THROW 50276, N'El monto de la devolución supera lo pagado por el cliente.', 1;
    SET @Datos = (SELECT @IdReserva AS IdReserva, @Monto AS Monto, @Metodo AS Metodo FOR JSON PATH, WITHOUT_ARRAY_WRAPPER);
    SET @Resumen = CONCAT('Devolución excepcional de CRC ', FORMAT(@Monto, 'N2', 'es-CR'), ' (', @Metodo, ') en la reservación ', @Codigo);
    BEGIN TRY
        BEGIN TRAN;
        EXEC adm.sp_CrearSolicitud 'DEVOLUCION_EXCEPCIONAL', 'RESERVA', @IdReserva, @Codigo, @Resumen, @Datos, @Motivo,
                                   @IdUsuario, @Jefe, @IdSolicitud OUTPUT;
        COMMIT;
    END TRY
    BEGIN CATCH IF @@TRANCOUNT > 0 ROLLBACK; THROW; END CATCH
END
GO
IF @@TRANCOUNT=0 SET NOEXEC ON;
GO
IF DATABASE_PRINCIPAL_ID('rol_api') IS NOT NULL
BEGIN
    -- Procedimientos internos: solo los llaman la facturación de estadía y la de penalización
    DENY EXECUTE ON fac.sp_AsignarMedioPago TO rol_api;
    DENY EXECUTE ON adm.sp_ExigirSinSolicitudPendiente TO rol_api;
END;
INSERT dbo.VersionEsquema(Version,Nombre) VALUES(20,N'Correcciones de las pruebas integrales');
COMMIT;
GO
SET NOEXEC OFF;
GO
GO
