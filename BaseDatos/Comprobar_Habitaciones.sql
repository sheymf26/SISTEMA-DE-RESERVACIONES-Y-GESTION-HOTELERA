-- Solo lectura. Ejecutar después de aplicar 001, 002 y 003.
USE HotelDB;
GO
SET NOCOUNT ON;

SELECT Version, Nombre, FechaAplicacion FROM dbo.VersionEsquema ORDER BY Version;

SELECT
    (SELECT COUNT(*) FROM hab.Edificio) AS Edificios,
    (SELECT COUNT(*) FROM hab.Piso) AS Pisos,
    (SELECT COUNT(*) FROM hab.Habitacion) AS Habitaciones,
    (SELECT COUNT(*) FROM hab.HabitacionFoto) AS Fotografias;

SELECT IdPiso, NumeroEnPiso, COUNT(*) AS Duplicados
FROM hab.Habitacion
GROUP BY IdPiso, NumeroEnPiso
HAVING COUNT(*) > 1;

SELECT h.IdHabitacion AS UbicacionInvalida
FROM hab.Habitacion h
JOIN hab.Piso p ON p.IdPiso = h.IdPiso
JOIN hab.Edificio e ON e.IdEdificio = p.IdEdificio
WHERE h.NumeroEnPiso NOT BETWEEN 1 AND 10
   OR p.Numero NOT BETWEEN 1 AND 6 OR e.Numero NOT BETWEEN 1 AND 4;

SELECT COUNT(*) AS UbicacionesDisponibles
FROM hab.Piso p
CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6),(7),(8),(9),(10)) n(Numero)
WHERE NOT EXISTS (
    SELECT 1 FROM hab.Habitacion h WHERE h.IdPiso = p.IdPiso AND h.NumeroEnPiso = n.Numero
);

SELECT IdHabitacion, COUNT(*) AS Principales
FROM hab.HabitacionFoto WHERE EsPrincipal = 1
GROUP BY IdHabitacion HAVING COUNT(*) > 1;

SELECT SCHEMA_NAME(schema_id) AS Esquema, name AS Procedimiento
FROM sys.procedures
WHERE object_id IN (
    OBJECT_ID('hab.sp_RegistrarHabitacion'), OBJECT_ID('hab.sp_AdministrarFotoHabitacion'),
    OBJECT_ID('hab.sp_ObtenerHabitacionParaEditar'), OBJECT_ID('seg.sp_ObtenerUsuario'),
    OBJECT_ID('seg.sp_ObtenerEstadoSesion'), OBJECT_ID('seg.sp_CambiarPasswordVerificado')
);
GO
