using System.Data;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.Api.Seguridad;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;

var database=args.FirstOrDefault(a=>a.StartsWith("--base="))?[7..]??"HotelDB_Compat010_Prueba_20261203_A";
var lectura=args.Contains("--solo-lectura");
if(database!="HotelDB"&&!database.StartsWith("HotelDB_Compat010_Prueba_"))throw new Exception("Base no autorizada");
if(!lectura&&database=="HotelDB")throw new Exception("Las pruebas con fixtures solo se ejecutan en una copia");
await using var sql=new SqlConnection($@"Server=Jafet\SQLEXPRESS;Database={database};Integrated Security=True;TrustServerCertificate=True;Application Name=HotelPruebasCompatibilidad");
await sql.OpenAsync();
if(await sql.ExecuteScalarAsync<string>("SELECT @@SERVERNAME")!="Jafet\\SQLEXPRESS")throw new Exception("Instancia incorrecta");
var options=new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options;
await using var db=new HotelDbContext(options);
var sp=new EjecutorSp(db);var cocina=new RepositorioCocina(db,sp);var planilla=new RepositorioPlanilla(db,sp);var reportes=new RepositorioReportes(sp);
var checks=0;
void Check(bool ok,string message){if(!ok)throw new Exception(message);checks++;Console.WriteLine("OK: "+message);}
async Task<Dictionary<string,string>> Snapshot(){
 var tables=(await sql.QueryAsync<string>("SELECT QUOTENAME(s.name)+'.'+QUOTENAME(t.name) FROM sys.tables t JOIN sys.schemas s ON s.schema_id=t.schema_id ORDER BY s.name,t.name")).ToList();
 var result=new Dictionary<string,string>();foreach(var table in tables){var rows=(await sql.QueryAsync<string>($"SELECT (SELECT t.* FOR JSON PATH,WITHOUT_ARRAY_WRAPPER,INCLUDE_NULL_VALUES) FROM {table} t")).Select(r=>Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(r)))).OrderBy(r=>r,StringComparer.Ordinal);result[table]=Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\n",rows))));}return result;
}
var before=await Snapshot();
Check(await db.Database.CanConnectAsync(),"EF Core conecta a la instancia y base autorizadas");
Check(await db.Habitacion.CountAsync()==240,"240 habitaciones presentes");
Check(await db.Usuario.AnyAsync(u=>u.IdUsuario==12&&u.Activo)&&await db.Empleado.AnyAsync(e=>e.IdEmpleado==12),"Jefe y empleado conservan Id 12");
Check(await db.Rol.CountAsync()==7,"Siete roles conservados");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.Persona WHERE IdPersona=12 AND TipoIdentificacion='PENDIENTE' AND EsCuentaInicialPrueba=1 AND Identificacion=IdentificacionLegado")==1,"La cuenta de prueba conserva identificación antigua y marca pendiente explícita");
var failures=new List<string>();
foreach(var entity in db.Model.GetEntityTypes()){
 try{await (Task)typeof(EntityRead).GetMethod(nameof(EntityRead.Read))!.MakeGenericMethod(entity.ClrType).Invoke(null,new object[]{db})!;checks++;}
 catch(Exception e){failures.Add(entity.ClrType.Name+": "+(e.InnerException??e).Message);}
}
foreach(var f in failures)Console.WriteLine("ERROR EF: "+f);
Check(failures.Count==0,"Todas las entidades y vistas EF permiten consultas materializadas");
Check((await cocina.ListarProductosAsync(null,true,default)).Count==6,"Cocina lee los seis productos y CodigoCabys nullable");
Check((await cocina.ListarCategoriasAsync(true,default)).Count==4,"Cocina lee las cuatro categorías originales");
await cocina.ObtenerMenuPublicoAsync(default);await cocina.ListarAsync(new FiltroPedidos(),null,default);checks+=2;
Check((await planilla.ListarEmpleadosAsync(new FiltroEmpleados(),default)).Total==1,"Planilla relaciona el empleado con Persona");
Check((await planilla.ObtenerEmpleadoAsync(12,default))?.TipoIdentificacion=="PENDIENTE","Planilla lee al Jefe sin inventar identificación real");
await planilla.ListarHorasAsync(new FiltroHoras(),default);await planilla.ListarPlanillasAsync(new FiltroPlanillas(),default);checks+=2;
var hoy=DateOnly.FromDateTime(await sql.ExecuteScalarAsync<DateTime>("SELECT CAST(SYSDATETIME() AS date)"));
await reportes.IngresosAsync(12,hoy,hoy,"DIA",default);await reportes.OcupacionAsync(12,hoy,hoy,default);await reportes.ClientesFrecuentesAsync(12,hoy,hoy,20,default);await reportes.ProductosMasVendidosAsync(12,hoy,hoy,20,default);
Check((await reportes.ResumenDiaAsync(12,default)).Habitaciones==240,"Los cinco reportes ejecutan y resumen 240 habitaciones");checks+=4;
var seguridad=new RepositorioSeguridad(db,sp);var jefe=await seguridad.ObtenerUsuarioPorIdAsync(12,default);
Check(jefe is {Activo:true}&&jefe.IdUsuario==12,"El procedimiento de autenticación lee al Jefe sin iniciar sesión ni cambiar sus credenciales");
Check((await new RepositorioPerfil(sp).ObtenerAsync(12,default))?.IdUsuario==12,"Perfil sigue vinculado al Jefe");
var hab=await new RepositorioHabitaciones(db,sp,new RepositorioCatalogoHabitaciones(db,sp)).ListarGestionAsync(new(IdEdificio:1,Piso:3),default);
Check(hab.Total==10,"Gestión de habitaciones conserva filtros y datos reales");
if(!lectura){
 await using(var tx=await db.Database.BeginTransactionAsync()){
  try{
   await db.Database.ExecuteSqlRawAsync("EXEC sys.sp_set_session_context @key=N'IdUsuario',@value=12; CREATE USER HotelCompatPruebaApi WITHOUT LOGIN; ALTER ROLE rol_api ADD MEMBER HotelCompatPruebaApi;");
   await db.Database.ExecuteSqlRawAsync("EXECUTE AS USER='HotelCompatPruebaApi';");
   Check((await new RepositorioPerfil(sp).ObtenerAsync(12,default))?.IdUsuario==12,"rol_api puede leer el perfil mediante procedimientos");
   await cocina.ListarProductosAsync(null,true,default);await planilla.ListarEmpleadosAsync(new(),default);await reportes.ResumenDiaAsync(12,default);checks+=3;
   var categoria=await cocina.CrearCategoriaAsync(new("PRUEBA_COMPAT_TRANSACCIONAL"),default);
   var prod=await cocina.CrearProductoAsync(new(categoria,"PRUEBA_COMPAT_TRANSACCIONAL",null,1000,1,10,"0000000000000"),default);
   Check((await cocina.ObtenerProductoAsync(prod,default))?.CodigoCabys=="0000000000000","rol_api crea producto con CABYS de prueba solo en copia");
   var puesto=await db.Puesto.Where(p=>p.Activo).Select(p=>p.IdPuesto).FirstAsync();
   var suf=Guid.NewGuid().ToString("N")[..10].ToUpperInvariant();
   var empleado=await planilla.RegistrarEmpleadoAsync(new(new DatosPersona("PASAPORTE","TST"+suf,"PRUEBA","TRANSACCIONAL",suf+"@example.invalid",null),new DatosEmpleado(puesto,"MENSUAL",100000,hoy)),12,default);
   Check(await db.Persona.AnyAsync(p=>p.IdPersona==empleado),"Alta de empleado conserva IdEmpleado=IdPersona sobre la tabla IDENTITY antigua");
   var nuevo=new DynamicParameters(new {IdPersona=empleado,NombreUsuario="prueba_"+suf,PasswordHash=new HasherPasswordIdentity().Hashear("SoloFixture_"+suf),CodigoRol="JEFE",IdUsuarioAdmin=12});nuevo.Add("IdUsuario",dbType:DbType.Int32,direction:ParameterDirection.Output);
   await sp.EjecutarAsync("seg.sp_CrearUsuario",nuevo,default);
   Check(nuevo.Get<int>("IdUsuario")==empleado,"Alta de usuario preserva la identidad compartida sin recrear al Jefe existente");
   var mismo=new DynamicParameters(new {TipoIdentificacion="PASAPORTE",Identificacion="TST"+suf,Nombre="PRUEBA",Apellidos="TRANSACCIONAL",Correo=suf+"@example.invalid"});mismo.Add("IdCliente",dbType:DbType.Int32,direction:ParameterDirection.Output);
   await sp.EjecutarAsync("res.sp_RegistrarCliente",mismo,default);
   Check(mismo.Get<int>("IdCliente")==empleado,"Empleado y cliente reutilizan la misma Persona sin duplicarla");
   Check(await sql.ExecuteScalarAsync<int>("SELECT IdUsuario FROM rh.Empleado WHERE IdEmpleado=@id",new{id=empleado},tx.GetDbTransaction())==empleado,"La asociación histórica de empleado y usuario también se mantiene");
   var horas=await planilla.GuardarHorasAsync(new(empleado,hoy,8,1),default);
   Check(await planilla.AprobarHorasAsync(new[]{horas},12,default)==1,"Registro y aprobación de horas funcionan con rol_api");
   var inicio=new DateOnly(hoy.Year,hoy.Month,1);var fin=inicio.AddMonths(1).AddDays(-1);
   var solicitud=new SolicitudPlanilla("MENSUAL",inicio,fin,fin);
   var nomina=await planilla.GenerarPlanillaAsync(solicitud,12,default);
   Check((await planilla.ObtenerPlanillaAsync(nomina,default))?.Lineas.Any(l=>l.IdEmpleado==empleado)==true,"Planilla genera detalles y cálculos para el empleado de prueba");
   await planilla.AnularAsync(nomina,12,default);checks++;
   nomina=await planilla.GenerarPlanillaAsync(solicitud,12,default);await planilla.AprobarAsync(nomina,empleado,default);await planilla.PagarAsync(nomina,12,default);
   Check((await planilla.ObtenerPlanillaAsync(nomina,default))?.Resumen.Estado=="PAGADA","Planilla permite anular borrador y generar/aprobar/pagar con separación de usuarios");
   var cliente=new DynamicParameters(new {TipoIdentificacion="PASAPORTE",Identificacion="CLI"+suf,Nombre="PRUEBA",Apellidos="TRANSACCIONAL",Correo="cli"+suf+"@example.invalid"});cliente.Add("IdCliente",dbType:DbType.Int32,direction:ParameterDirection.Output);await sp.EjecutarAsync("res.sp_RegistrarCliente",cliente,default);var cli=cliente.Get<int>("IdCliente");
   Check(await db.Persona.AnyAsync(p=>p.IdPersona==cli),"Alta de cliente mantiene IdCliente=IdPersona");
   var reserva=new DynamicParameters(new {IdCliente=cli,FechaEntrada=hoy,FechaSalida=hoy.AddDays(1),Canal="RECEPCION",Habitaciones="[{\"Adultos\":1,\"Ninos\":0}]",IdUsuario=12});reserva.Add("IdReserva",dbType:DbType.Int32,direction:ParameterDirection.Output);await sp.EjecutarAsync("res.sp_CrearReserva",reserva,default);var idReserva=reserva.Get<int>("IdReserva");
   var linea=await db.ReservaHabitacion.AsNoTracking().SingleAsync(l=>l.IdReserva==idReserva);
   Check(await db.ReservaHabitacionNoche.AnyAsync(n=>n.IdReservaHabitacion==linea.IdReservaHabitacion)&&linea.MontoTotal>0,"Reserva crea precios por noche y recalcula MontoTotal almacenado");
   var total=await db.Reserva.Where(r=>r.IdReserva==idReserva).Select(r=>r.Total).SingleAsync();
   await sp.EjecutarAsync("res.sp_RegistrarPago",new {IdReserva=idReserva,TipoMovimiento="ANTICIPO",Metodo="EFECTIVO",Monto=total,IdUsuario=12},default);await sp.EjecutarAsync("hab.sp_CheckIn",new {IdReserva=idReserva,IdUsuario=12},default);
   var pedido=await cocina.CrearPedidoAsync(linea.IdReservaHabitacion,$"[{{\"IdProducto\":{prod},\"Cantidad\":2}}]",null,null,default);
   foreach(var estado in new[]{"CONFIRMADO","EN_PREPARACION","EMPAQUETADO","EN_CAMINO","ENTREGADO"})await cocina.CambiarEstadoAsync(pedido,estado,12,default);
   Check((await cocina.ObtenerAsync(pedido,default))?.Seguimiento.Estado=="ENTREGADO","Cocina y servicio completan todas las etapas de un pedido");
   Check((await cocina.ObtenerProductoAsync(prod,default))?.Stock==8,"El pedido descuenta las existencias del producto de prueba");
   Check((await reportes.ProductosMasVendidosAsync(12,hoy,hoy,20,default)).Count>0,"Reportes incluye el pedido entregado de prueba");
   var personaEditada=await db.Persona.SingleAsync(p=>p.IdPersona==empleado);personaEditada.Telefono="12345678";await db.SaveChangesAsync();
   Check(await sql.ExecuteScalarAsync<string>("SELECT Telefono FROM rh.Empleado WHERE IdEmpleado=@id",new{id=empleado},tx.GetDbTransaction())=="12345678","Las actualizaciones de Persona sincronizan las columnas históricas sin perder relaciones");
   await db.Database.ExecuteSqlRawAsync("REVERT;");
  }finally{try{await db.Database.ExecuteSqlRawAsync("REVERT;");}catch{};await tx.RollbackAsync();db.ChangeTracker.Clear();}
 }
 foreach(var (tipo,ident) in new[]{("CEDULA","123"),("PENDIENTE","NOESOTRACUENTA")}){
  await using var tx=await db.Database.BeginTransactionAsync();var rejected=false;
  try{await db.Database.ExecuteSqlInterpolatedAsync($"INSERT dbo.Persona(TipoIdentificacion,Identificacion,Nombre,Apellidos,Correo) VALUES({tipo},{ident},'PRUEBA','INVALIDA',{Guid.NewGuid().ToString("N")+"@example.invalid"})");}catch(SqlException e)when(e.Number==547){rejected=true;}
  try{await tx.RollbackAsync();}catch(InvalidOperationException){};
  Check(rejected,"Se rechaza identificación inválida o pendiente en una persona nueva: "+tipo);
 }
 await using(var tx=await db.Database.BeginTransactionAsync()){
  var denied=false;
  try{await sp.EjecutarAsync("rh.sp_RegistrarEmpleado",new{TipoIdentificacion="PASAPORTE",Identificacion="TSTNOAUTORIZADO",Nombre="PRUEBA",Apellidos="INVALIDA",Correo="noautorizado@example.invalid",IdPuesto=1,TipoSalario="MENSUAL",MontoSalario=1,FechaIngreso=hoy,IdUsuarioAdmin=(int?)null,IdEmpleado=0},default);}catch(SqlException e)when(e.Number==50100){denied=true;}
  try{await tx.RollbackAsync();}catch(InvalidOperationException){};
  Check(denied,"El adaptador exige permiso PLANILLA:C aunque ejecute con propietario");
 }
}
var after=await Snapshot();
Check(before.Count==after.Count&&before.All(k=>after.TryGetValue(k.Key,out var v)&&v==k.Value),"SHA256 de todas las filas: ninguna tabla cambió tras las pruebas");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM dbo.VersionEsquema WHERE Version IN (10,11)")==2,"Migraciones 010 y 011 registradas");
Check(await sql.ExecuteScalarAsync<int>("SELECT COUNT(*) FROM sys.foreign_keys WHERE is_disabled=1 OR is_not_trusted=1")==0,"Llaves foráneas habilitadas y confiables");
Console.WriteLine($"{checks} comprobaciones aprobadas en {database}. Fixtures revertidos; datos y credenciales originales intactos.");

public static class EntityRead{public static async Task Read<T>(HotelDbContext db)where T:class{await db.Set<T>().AsNoTracking().Take(1).ToListAsync();}}
