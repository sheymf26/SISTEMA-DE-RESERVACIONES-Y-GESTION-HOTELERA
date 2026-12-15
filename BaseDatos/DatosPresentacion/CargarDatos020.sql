-- Carga de datos de presentación, NO migración. HotelDB debe permanecer en 020.
-- Ejecutar solo mediante Operador: parámetros, respaldo verificado, ensayo y transacción externa.
-- @Catalogo, @Credenciales (solo hashes), @Fotos y @IdAdministrador son parámetros enlazados.
-- No contiene contraseñas, no cambia cuentas anteriores y no actualiza stock/productos existentes.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF @@TRANCOUNT<>1 THROW 52901,N'La carga requiere una transacción externa controlada.',1;
IF DB_NAME()<>N'HotelDB' AND DB_NAME() NOT LIKE N'HotelDB_Presentacion[_]%'
 THROW 52902,N'Base no autorizada.',1;
IF (SELECT MAX(Version) FROM dbo.VersionEsquema)<>20
 OR (SELECT COUNT(*) FROM dbo.VersionEsquema)<>20
 THROW 52903,N'Se requiere el historial 001-020 completo.',1;
EXEC seg.sp_ExigirPermiso @IdAdministrador,'SEGURIDAD','C';
IF adm.fn_EsJefe(@IdAdministrador)<>1 THROW 52904,N'La carga requiere un Jefe existente.',1;

DECLARE @Rol varchar(30),@Usuario varchar(50),@Nombre varchar(60),@Id varchar(30),
        @Correo varchar(150),@Hash varchar(255),@Puesto int,@Persona int,@UsuarioNuevo int;
DECLARE cuentas CURSOR LOCAL FAST_FORWARD FOR
 SELECT Rol,Usuario,Nombre,Identificacion,Correo,PasswordHash,IdPuesto
 FROM OPENJSON(@Credenciales) WITH(Rol varchar(30),Usuario varchar(50),Nombre varchar(60),
 Identificacion varchar(30),Correo varchar(150),PasswordHash varchar(255),IdPuesto int);
OPEN cuentas;
FETCH NEXT FROM cuentas INTO @Rol,@Usuario,@Nombre,@Id,@Correo,@Hash,@Puesto;
WHILE @@FETCH_STATUS=0
BEGIN
 IF NOT EXISTS(SELECT 1 FROM seg.Rol r JOIN rh.Puesto p ON p.IdRol=r.IdRol
               WHERE r.Codigo=@Rol AND r.Activo=1 AND r.Ambito='SISTEMA' AND p.IdPuesto=@Puesto AND p.Activo=1)
  THROW 52905,N'Rol o puesto no autorizado.',1;
 IF @Rol NOT IN('ADMIN','MESERO','CONTADOR','PARQUEO','CAMARISTA','MANTENIMIENTO','BARTENDER')
  THROW 52906,N'No se permite crear otra cuenta para roles ya cubiertos.',1;
 IF EXISTS(SELECT 1 FROM seg.Usuario WHERE NombreUsuario=@Usuario)
 BEGIN
  IF NOT EXISTS(SELECT 1 FROM seg.Usuario u JOIN dbo.Persona p ON p.IdPersona=u.IdUsuario
                JOIN seg.UsuarioRol ur ON ur.IdUsuario=u.IdUsuario JOIN seg.Rol r ON r.IdRol=ur.IdRol
                JOIN rh.Empleado e ON e.IdEmpleado=u.IdUsuario
                WHERE u.NombreUsuario=@Usuario AND p.TipoIdentificacion='PASAPORTE' AND p.Identificacion=@Id
                AND p.Correo=@Correo AND p.Nombre=@Nombre AND p.Apellidos='Demostracion'
                AND r.Codigo=@Rol AND e.IdPuesto=@Puesto AND e.Activo=1 AND u.Activo=1
                AND (SELECT COUNT(*) FROM seg.UsuarioRol x WHERE x.IdUsuario=u.IdUsuario)=1)
   THROW 52907,N'El nombre de prueba ya pertenece a una cuenta diferente; no se modifica.',1;
 END
 ELSE
 BEGIN
  IF EXISTS(SELECT 1 FROM seg.UsuarioRol ur JOIN seg.Rol r ON r.IdRol=ur.IdRol
            JOIN seg.Usuario u ON u.IdUsuario=ur.IdUsuario WHERE r.Codigo=@Rol AND u.Activo=1 AND @Rol<>'ADMIN')
   THROW 52908,N'El rol ya tiene una cuenta activa: revisar antes de crear duplicados.',1;
  IF EXISTS(SELECT 1 FROM dbo.Persona WHERE TipoIdentificacion='PASAPORTE' AND Identificacion=@Id)
   THROW 52909,N'La identificación DEMO ya existe sin la cuenta prevista.',1;
  EXEC rh.sp_RegistrarEmpleado @TipoIdentificacion='PASAPORTE',@Identificacion=@Id,
       @Nombre=@Nombre,@Apellidos='Demostracion',@Correo=@Correo,@Telefono=NULL,
       @IdPuesto=@Puesto,@TipoSalario='POR_HORA',@MontoSalario=1,
       @CuentaIBAN=NULL,@FechaIngreso='20261215',@IdUsuarioAdmin=@IdAdministrador,
       @IdEmpleado=@Persona OUTPUT;
  EXEC seg.sp_CrearUsuario @IdPersona=@Persona,@NombreUsuario=@Usuario,@PasswordHash=@Hash,
       @CodigoRol=@Rol,@IdUsuarioAdmin=@IdAdministrador,@IdUsuario=@UsuarioNuevo OUTPUT;
  IF @UsuarioNuevo<>@Persona THROW 52910,N'La relación de la cuenta nueva no coincide.',1;
 END
 FETCH NEXT FROM cuentas INTO @Rol,@Usuario,@Nombre,@Id,@Correo,@Hash,@Puesto;
END
CLOSE cuentas;DEALLOCATE cuentas;

-- Únicamente categorías nuevas; no se modifica ninguna categoría anterior.
IF NOT EXISTS(SELECT 1 FROM coc.CategoriaMenu WITH(UPDLOCK,HOLDLOCK) WHERE Nombre=N'Entradas')
 INSERT coc.CategoriaMenu(Nombre,Activa,Area) VALUES(N'Entradas',1,'COCINA');

DECLARE @Productos TABLE(Nombre varchar(80),Categoria varchar(50),Descripcion varchar(300),
 Precio decimal(12,2),Minutos tinyint,Disponible bit);
INSERT @Productos SELECT nombre,categoria,descripcion,precio,minutosPreparacion,disponible
 FROM OPENJSON(@Catalogo,'$.productos') WITH(nombre varchar(80),categoria varchar(50),
 descripcion varchar(300),precio decimal(12,2),minutosPreparacion tinyint,disponible bit);
IF (SELECT COUNT(*) FROM @Productos)<>31 OR EXISTS(SELECT 1 FROM @Productos WHERE Precio<=0 OR Minutos NOT BETWEEN 1 AND 180)
 THROW 52911,N'Catálogo inesperado.',1;
IF EXISTS(SELECT 1 FROM @Productos p WHERE NOT EXISTS(SELECT 1 FROM coc.CategoriaMenu c WHERE c.Nombre COLLATE DATABASE_DEFAULT=p.Categoria AND c.Activa=1))
 THROW 52912,N'Falta una categoría activa.',1;
-- Si ya existe un producto, se conserva íntegro: no se cambian precios, descripción o stock.
INSERT coc.ProductoMenu(IdCategoria,Nombre,Descripcion,Precio,MinutosPreparacion,Stock,CodigoCabys,Disponible)
 SELECT c.IdCategoria,p.Nombre,p.Descripcion,p.Precio,p.Minutos,NULL,NULL,p.Disponible
 FROM @Productos p JOIN coc.CategoriaMenu c ON c.Nombre COLLATE DATABASE_DEFAULT=p.Categoria
 WHERE NOT EXISTS(SELECT 1 FROM coc.ProductoMenu x WITH(UPDLOCK,HOLDLOCK) WHERE x.Nombre COLLATE DATABASE_DEFAULT=p.Nombre);

-- Fotografías nuevas solo para habitaciones sin galería. No se elimina ni reemplaza ninguna.
-- UQ_HabitacionFoto_Ruta exige una referencia unica por habitacion; los mismos bytes pueden reutilizarse.
DECLARE @Habitacion int,@Version binary(8),@Ruta varchar(100);
DECLARE galerias CURSOR LOCAL FAST_FORWARD FOR
 SELECT h.IdHabitacion,h.RowVer,LOWER(LEFT(CONVERT(varchar(64),HASHBYTES('SHA2_256',CONCAT(CONVERT(varchar(12),h.IdHabitacion),'|',j.Referencia)),2),32))+'.jpg'
 FROM hab.Habitacion h
 JOIN OPENJSON(@Fotos) WITH(IdTipoHabitacion int,Referencia varchar(100)) j
      ON j.IdTipoHabitacion=h.IdTipoHabitacion
 WHERE NOT EXISTS(SELECT 1 FROM hab.HabitacionFoto f WHERE f.IdHabitacion=h.IdHabitacion)
 ORDER BY h.IdHabitacion;
OPEN galerias;
FETCH NEXT FROM galerias INTO @Habitacion,@Version,@Ruta;
WHILE @@FETCH_STATUS=0
BEGIN
 EXEC hab.sp_AdministrarFotoHabitacion @IdHabitacion=@Habitacion,@RowVersion=@Version,
      @Operacion='AGREGAR',@IdUsuario=@IdAdministrador,@IdFoto=NULL,@RutaArchivo=@Ruta,@EsPrincipal=1;
 FETCH NEXT FROM galerias INTO @Habitacion,@Version,@Ruta;
END
CLOSE galerias;DEALLOCATE galerias;
