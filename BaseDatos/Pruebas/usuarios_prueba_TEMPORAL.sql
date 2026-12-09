/* ============================================================================
   USUARIOS DE PRUEBA — SOLO PARA DESARROLLO. NO SUBIR AL REPOSITORIO.
   Contraseña de todos: 1234 (hash PBKDF2 de ASP.NET Identity; la BD no acepta texto plano)
   Ejecutar en SSMS con tu usuario de Windows (sysadmin), no con hotel_api:
   el rol JEFE solo lo puede asignar el Jefe General o un sysadmin.

   IMPORTANTE: mientras shey.jefe exista NO ejecutes --aprovisionar-jefe.
   El aprovisionamiento tomaría a shey.jefe como Jefe inicial y lo guardaría en
   seg.Aprovisionamiento, que es permanente: ya no podrías borrarlo.
   ============================================================================ */
USE HotelDB;
GO
SET XACT_ABORT ON;
BEGIN TRAN;

DECLARE @Hash VARCHAR(255) = 'AQAAAAIAAYagAAAAEMHwJk9MM95kPZXJbaNhKQabfOYAEAaAdcGO+qx+6wEZcTBJt6t7XLr/zhjGGlwFoQ==';

DECLARE @Pruebas TABLE (Usuario VARCHAR(50), Rol VARCHAR(30), Puesto VARCHAR(60), Cedula VARCHAR(9), Nombre VARCHAR(60));
INSERT @Pruebas VALUES
 ('shey.jefe',      'JEFE',          'Administrador', '900000001', 'Shey Jefe'),
 ('shey.admin',     'ADMIN',         'Administrador', '900000002', 'Shey Admin'),
 ('shey.recepcion', 'RECEPCIONISTA', 'Recepcionista', '900000003', 'Shey Recepción'),
 ('shey.cocina',    'COCINERO',      'Cocinero',      '900000004', 'Shey Cocina'),
 ('shey.mesero',    'MESERO',        'Mesero',        '900000005', 'Shey Mesero'),
 ('shey.contador',  'CONTADOR',      'Contador',      '900000006', 'Shey Contador'),
 ('shey.cliente',   'CLIENTE',       NULL,            '900000007', 'Shey Cliente');   -- solo entra a la app, no a la web

DECLARE @U VARCHAR(50), @Rol VARCHAR(30), @Puesto VARCHAR(60), @Ced VARCHAR(9), @Nom VARCHAR(60), @Id INT;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR SELECT Usuario, Rol, Puesto, Cedula, Nombre FROM @Pruebas;
OPEN c;
FETCH NEXT FROM c INTO @U, @Rol, @Puesto, @Ced, @Nom;
WHILE @@FETCH_STATUS = 0
BEGIN
    INSERT dbo.Persona(TipoIdentificacion, Identificacion, Nombre, Apellidos, Correo)
    VALUES ('CEDULA', @Ced, @Nom, 'Pruebas', @U + '@pruebas.test');
    SET @Id = SCOPE_IDENTITY();

    -- Roles SISTEMA exigen empleado activo; el rol CLIENTE (APP) exige cliente activo
    IF @Puesto IS NOT NULL
        INSERT rh.Empleado(IdEmpleado, IdPuesto, TipoSalario, MontoSalario, FechaIngreso)
        SELECT @Id, IdPuesto, 'MENSUAL', 500000, CAST(GETDATE() AS DATE) FROM rh.Puesto WHERE Nombre = @Puesto;
    ELSE
        INSERT res.Cliente(IdCliente) VALUES (@Id);

    INSERT seg.Usuario(IdUsuario, NombreUsuario, PasswordHash, DebeCambiarPassword) VALUES (@Id, @U, @Hash, 0);
    INSERT seg.UsuarioRol(IdUsuario, IdRol) SELECT @Id, IdRol FROM seg.Rol WHERE Codigo = @Rol;

    FETCH NEXT FROM c INTO @U, @Rol, @Puesto, @Ced, @Nom;
END
CLOSE c; DEALLOCATE c;

COMMIT;

SELECT u.IdUsuario, u.NombreUsuario, r.Codigo AS Rol
FROM seg.Usuario u JOIN seg.UsuarioRol ur ON ur.IdUsuario = u.IdUsuario JOIN seg.Rol r ON r.IdRol = ur.IdRol
WHERE u.NombreUsuario LIKE 'shey.%';
GO

/* ============================================================================
   BORRAR LOS USUARIOS DE PRUEBA (ejecuta solo esta parte cuando termines)
   Si con ellos creaste reservas, pagos, facturas, planillas, horas o bloqueos,
   esos registros los referencian y el DELETE fallará por llave foránea: borra
   primero esos datos de prueba o desactívalos con
   UPDATE seg.Usuario SET Activo = 0 WHERE NombreUsuario LIKE 'shey.%';
   ============================================================================

USE HotelDB;
SET XACT_ABORT ON;
BEGIN TRAN;
DECLARE @Ids TABLE (Id INT PRIMARY KEY);
INSERT @Ids SELECT IdUsuario FROM seg.Usuario WHERE NombreUsuario LIKE 'shey.%';

DELETE FROM seg.UsuarioRol           WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM seg.RefreshToken         WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM seg.IntentoLogin         WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM seg.RecuperacionPassword WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM seg.UsuarioFoto          WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM seg.Usuario              WHERE IdUsuario IN (SELECT Id FROM @Ids);
DELETE FROM rh.Empleado              WHERE IdEmpleado IN (SELECT Id FROM @Ids);
DELETE FROM res.Cliente              WHERE IdCliente IN (SELECT Id FROM @Ids);
DELETE FROM dbo.Persona              WHERE IdPersona IN (SELECT Id FROM @Ids);
COMMIT;
*/
