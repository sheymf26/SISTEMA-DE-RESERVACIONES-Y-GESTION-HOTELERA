-- SOLO lectura. Correrlo después de 019 (y antes de 020). No modifica nada.
SET NOCOUNT ON;
SELECT Version, Nombre FROM dbo.VersionEsquema WHERE Version = 19;
SELECT v.Nombre, IIF(OBJECT_ID(v.Nombre) IS NULL, 'FALTA', 'OK') Existe
FROM (VALUES ('hab.VehiculoReserva'), ('hab.sp_EmitirLlaveCliente'), ('hab.sp_RevocarLlaveCliente'), ('hab.sp_RegistrarVehiculoReserva'),
             ('hab.sp_EliminarVehiculoReserva'), ('hab.sp_ListarVehiculosReserva'), ('hab.sp_BuscarReservasParqueo'),
             ('hab.trg_Tarjeta_Validar')) v(Nombre);
-- Cambios dentro de objetos existentes
SELECT IIF(OBJECT_DEFINITION(OBJECT_ID('hab.trg_Tarjeta_Validar')) LIKE '%APP-%', 'OK', 'ANTERIOR') TriggerTarjetaApp,
       IIF(OBJECT_DEFINITION(OBJECT_ID('hab.sp_BuscarReservasParqueo')) LIKE '%VehiculosAnunciados%', 'OK', 'ANTERIOR') BusquedaParqueo;
-- Permisos de rol_api: EXECUTE en los cinco procedimientos nuevos y sin escritura directa en la tabla
SELECT p.permission_name, p.state_desc, OBJECT_SCHEMA_NAME(p.major_id) + '.' + OBJECT_NAME(p.major_id) Objeto
FROM sys.database_permissions p
WHERE p.grantee_principal_id = DATABASE_PRINCIPAL_ID('rol_api')
  AND p.major_id IN (OBJECT_ID('hab.VehiculoReserva'), OBJECT_ID('hab.sp_EmitirLlaveCliente'), OBJECT_ID('hab.sp_RevocarLlaveCliente'),
                     OBJECT_ID('hab.sp_RegistrarVehiculoReserva'), OBJECT_ID('hab.sp_EliminarVehiculoReserva'), OBJECT_ID('hab.sp_ListarVehiculosReserva'))
ORDER BY Objeto, p.permission_name;
SELECT (SELECT COUNT(*) FROM hab.VehiculoReserva) Vehiculos, (SELECT COUNT(*) FROM hab.Habitacion) Habitaciones,
       (SELECT COUNT(*) FROM res.Reserva) Reservas, (SELECT COUNT(*) FROM seg.Usuario) Usuarios;
