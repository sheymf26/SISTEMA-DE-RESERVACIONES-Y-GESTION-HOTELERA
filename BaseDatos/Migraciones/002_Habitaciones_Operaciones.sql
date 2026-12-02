-- Escrituras mediante procedimientos: conserva los DENY/GRANT del rol_api original.
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRY
    BEGIN TRANSACTION;
    DECLARE @Resultado INT;
    EXEC @Resultado = sys.sp_getapplock @Resource = N'HotelDB.Actualizaciones',
        @LockMode = 'Exclusive', @LockOwner = 'Transaction', @LockTimeout = 10000;
    IF @Resultado < 0 THROW 50900, N'No se pudo bloquear la actualización.', 1;
    IF OBJECT_ID(N'dbo.VersionEsquema', N'U') IS NULL OR OBJECT_ID(N'hab.HabitacionFoto', N'U') IS NULL
        THROW 50903, N'Aplique primero 001_Habitaciones_Fotografias.sql.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 1)
        THROW 50903, N'Falta registrar la actualización 001.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.VersionEsquema WHERE Version = 2)
    BEGIN
        IF OBJECT_ID(N'hab.sp_GuardarHabitacion', N'P') IS NOT NULL
           OR OBJECT_ID(N'hab.sp_AdministrarFotoHabitacion', N'P') IS NOT NULL
            THROW 50904, N'Existen procedimientos del módulo sin versión registrada. Revise antes de continuar.', 1;

        EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_GuardarHabitacion
    @IdHabitacion INT OUTPUT,
    @IdTipoHabitacion INT,
    @Estado VARCHAR(15),
    @Amenidades NVARCHAR(MAX),
    @IdUsuario INT,
    @Activa BIT = 1,
    @RowVersion BINARY(8) = NULL,
    @IdEdificio INT = NULL,
    @IdPiso INT = NULL,
    @NumeroEnPiso TINYINT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @Crear BIT = IIF(@IdHabitacion IS NULL, 1, 0);
    DECLARE @Accion CHAR(1) = IIF(@Crear = 1, ''C'', ''E'');
    EXEC seg.sp_ExigirPermiso @IdUsuario, ''HABITACIONES'', @Accion;
    IF @Estado NOT IN (''DISPONIBLE'',''OCUPADA'',''LIMPIEZA'',''MANTENIMIENTO'',''FUERA_SERVICIO'') OR @Estado IS NULL
        THROW 50910, N''El estado no es válido.'', 1;
    IF ISJSON(@Amenidades) <> 1 OR LEFT(LTRIM(@Amenidades), 1) <> ''[''
        THROW 50911, N''Las amenidades deben enviarse como un arreglo JSON.'', 1;
    IF EXISTS (SELECT 1 FROM OPENJSON(@Amenidades) WHERE type <> 2 OR TRY_CONVERT(INT, value) IS NULL)
       OR (SELECT COUNT(*) FROM OPENJSON(@Amenidades)) > 100
        THROW 50911, N''El arreglo de amenidades no es válido.'', 1;
    DECLARE @Extras TABLE (IdAmenidad INT PRIMARY KEY);
    INSERT @Extras SELECT DISTINCT CONVERT(INT, value) FROM OPENJSON(@Amenidades);

    BEGIN TRY
        SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;
        BEGIN TRANSACTION;
        EXEC res.sp_BloquearDisponibilidad;
        DECLARE @TipoActual INT, @EstadoActual VARCHAR(15), @ActivaActual BIT, @VersionActual BINARY(8);
        IF @Crear = 0
        BEGIN
            SELECT @TipoActual = IdTipoHabitacion, @EstadoActual = Estado,
                   @ActivaActual = Activa, @VersionActual = RowVer
            FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK) WHERE IdHabitacion = @IdHabitacion;
            IF @VersionActual IS NULL THROW 50030, N''La habitación no existe.'', 1;
            IF @RowVersion IS NULL OR @VersionActual <> @RowVersion
                THROW 50082, N''Otro usuario modificó la habitación. Vuelva a consultarla antes de guardar.'', 1;
        END;
        IF NOT EXISTS (SELECT 1 FROM hab.TipoHabitacion WHERE IdTipoHabitacion = @IdTipoHabitacion
                       AND (Activo = 1 OR @TipoActual = @IdTipoHabitacion))
            THROW 50912, N''El tipo no existe o está inactivo.'', 1;
        IF EXISTS (SELECT 1 FROM @Extras x WHERE NOT EXISTS (
            SELECT 1 FROM hab.Amenidad a WHERE a.IdAmenidad = x.IdAmenidad
              AND (a.Activa = 1 OR EXISTS (SELECT 1 FROM hab.HabitacionAmenidad ha
                   WHERE ha.IdHabitacion = @IdHabitacion AND ha.IdAmenidad = a.IdAmenidad))))
            THROW 50913, N''Una amenidad no existe o está inactiva.'', 1;

        IF @Crear = 1
        BEGIN
            IF @Estado = ''OCUPADA'' THROW 50914, N''OCUPADA corresponde únicamente al check-in.'', 1;
            DECLARE @CodigoEdificio CHAR(1), @PisoNumero TINYINT;
            SELECT @CodigoEdificio = e.Codigo, @PisoNumero = p.Numero
            FROM hab.Piso p JOIN hab.Edificio e ON e.IdEdificio = p.IdEdificio
            WHERE p.IdPiso = @IdPiso AND e.IdEdificio = @IdEdificio
              AND e.Numero BETWEEN 1 AND 4 AND p.Numero BETWEEN 1 AND 6;
            IF @CodigoEdificio IS NULL OR @NumeroEnPiso IS NULL OR @NumeroEnPiso NOT BETWEEN 1 AND 10
                THROW 50915, N''Seleccione una ubicación válida del hotel.'', 1;
            IF (SELECT COUNT(*) FROM hab.Habitacion WITH (UPDLOCK, HOLDLOCK)) >= 240
                THROW 50916, N''El inventario está completo. No hay más ubicaciones disponibles.'', 1;
            IF EXISTS (SELECT 1 FROM hab.Habitacion WHERE IdPiso = @IdPiso AND NumeroEnPiso = @NumeroEnPiso)
                THROW 50917, N''Ya existe una habitación en esa ubicación.'', 1;
            INSERT hab.Habitacion(IdPiso, NumeroEnPiso, Codigo, IdTipoHabitacion, Estado, Activa)
            VALUES (@IdPiso, @NumeroEnPiso,
                CONCAT(@CodigoEdificio, ''-'', @PisoNumero, RIGHT(CONCAT(''0'', @NumeroEnPiso), 2)),
                @IdTipoHabitacion, @Estado, 1);
            SET @IdHabitacion = CONVERT(INT, SCOPE_IDENTITY());
            INSERT hab.HabitacionAmenidad(IdHabitacion, IdAmenidad)
            SELECT @IdHabitacion, IdAmenidad FROM @Extras;
        END
        ELSE
        BEGIN
            IF @EstadoActual <> @Estado AND (@EstadoActual = ''OCUPADA'' OR @Estado = ''OCUPADA'')
                THROW 50914, N''La ocupación se administra mediante check-in y check-out.'', 1;
            IF (@TipoActual <> @IdTipoHabitacion OR @ActivaActual <> @Activa OR @EstadoActual <> @Estado)
               AND EXISTS (
                SELECT 1 FROM res.ReservaHabitacion l WITH (UPDLOCK, HOLDLOCK)
                JOIN res.Reserva r ON r.IdReserva = l.IdReserva
                WHERE l.IdHabitacion = @IdHabitacion AND l.Estado = ''ACTIVA''
                  AND (r.Estado = ''CHECKIN'' OR (l.FechaHasta >= CAST(SYSDATETIME() AS DATE)
                       AND r.Estado IN (''PENDIENTE'',''CONFIRMADA''))))
                THROW 50918, N''Hay reservas vigentes o futuras. Reubíquelas antes de cambiar tipo, condición activa o estado.'', 1;
            IF @EstadoActual <> @Estado AND @Estado = ''DISPONIBLE'' AND EXISTS (
                SELECT 1 FROM hab.BloqueoHabitacion WHERE IdHabitacion = @IdHabitacion
                  AND Activo = 1 AND FechaHasta > CAST(SYSDATETIME() AS DATE))
                THROW 50919, N''Existen bloqueos activos. Revise el proceso de mantenimiento.'', 1;
            UPDATE hab.Habitacion SET IdTipoHabitacion = @IdTipoHabitacion, Activa = @Activa
            WHERE IdHabitacion = @IdHabitacion AND RowVer = @RowVersion;
            IF @@ROWCOUNT <> 1 THROW 50082, N''La habitación cambió durante la operación.'', 1;
            IF @EstadoActual <> @Estado
                EXEC hab.sp_CambiarEstadoHabitacion @IdHabitacion, @Estado, @IdUsuario;

            -- Reutilizar el procedimiento aprobado para las diferencias de amenidades.
            DECLARE @Cambios TABLE (IdAmenidad INT PRIMARY KEY, Asignar BIT);
            INSERT @Cambios
            SELECT ha.IdAmenidad, 0 FROM hab.HabitacionAmenidad ha
            WHERE ha.IdHabitacion = @IdHabitacion AND NOT EXISTS (SELECT 1 FROM @Extras x WHERE x.IdAmenidad = ha.IdAmenidad);
            INSERT @Cambios
            SELECT x.IdAmenidad, 1 FROM @Extras x WHERE NOT EXISTS (
                SELECT 1 FROM hab.HabitacionAmenidad ha WHERE ha.IdHabitacion = @IdHabitacion AND ha.IdAmenidad = x.IdAmenidad);
            DECLARE @IdAmenidad INT, @Asignar BIT;
            WHILE EXISTS (SELECT 1 FROM @Cambios)
            BEGIN
                SELECT TOP (1) @IdAmenidad = IdAmenidad, @Asignar = Asignar FROM @Cambios ORDER BY IdAmenidad;
                EXEC hab.sp_ConfigurarAmenidad @IdAmenidad = @IdAmenidad, @Asignar = @Asignar,
                    @IdHabitacion = @IdHabitacion, @IdUsuario = @IdUsuario;
                DELETE @Cambios WHERE IdAmenidad = @IdAmenidad;
            END;
        END;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;';

        EXEC sys.sp_executesql N'CREATE OR ALTER PROCEDURE hab.sp_AdministrarFotoHabitacion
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

        INSERT dbo.VersionEsquema(Version, Nombre) VALUES (2, N'Habitaciones: escrituras protegidas');
    END;
    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

