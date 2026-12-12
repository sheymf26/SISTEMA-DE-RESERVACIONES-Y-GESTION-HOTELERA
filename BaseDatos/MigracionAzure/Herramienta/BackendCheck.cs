using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

public static class BackendCheck{
 public static async Task<int> Run(SqlConnection sql){
  var count=0;void Check(bool ok,string text){if(!ok)throw new Exception(text);count++;Console.WriteLine("OK backend: "+text);}
  await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
  Check(await db.Database.CanConnectAsync(),"EF Core conecta");
  foreach(var entity in db.Model.GetEntityTypes()){await (Task)typeof(BackendCheck).GetMethod(nameof(ReadEntity))!.MakeGenericMethod(entity.ClrType).Invoke(null,[db])!;count++;}
  Check(await db.Habitacion.CountAsync()==240,"240 habitaciones");Check(await db.Usuario.AnyAsync(u=>u.IdUsuario==12&&u.Activo),"Jefe activo con identificador conservado");Check(await db.Rol.CountAsync()==7,"siete roles");
  var sp=new EjecutorSp(db);var kitchen=new RepositorioCocina(db,sp);var payroll=new RepositorioPlanilla(db,sp);var reports=new RepositorioReportes(sp);
  Check((await kitchen.ListarProductosAsync(null,true,default)).Count==6,"productos de cocina y CABYS");await kitchen.ObtenerMenuPublicoAsync(default);await kitchen.ListarAsync(new FiltroPedidos(),null,default);count+=2;
  Check((await payroll.ListarEmpleadosAsync(new(),default)).Total==1,"empleado y Persona asociados");Check((await payroll.ObtenerEmpleadoAsync(12,default))?.TipoIdentificacion=="PENDIENTE","identificación pendiente de prueba conservada");await payroll.ListarPlanillasAsync(new(),default);await payroll.ListarHorasAsync(new(),default);count+=2;
  var today=DateOnly.FromDateTime(DateTime.Today);await reports.IngresosAsync(12,today,today,"DIA",default);await reports.OcupacionAsync(12,today,today,default);await reports.ClientesFrecuentesAsync(12,today,today,20,default);await reports.ProductosMasVendidosAsync(12,today,today,20,default);count+=4;Check((await reports.ResumenDiaAsync(12,default)).Habitaciones==240,"cinco reportes y resumen");
  Check((await new RepositorioPerfil(sp).ObtenerAsync(12,default))?.IdUsuario==12,"perfil del Jefe");Check(await new RepositorioPerfil(sp).EstaInicializadoAsync(default),"aprovisionamiento existente reconocido sin ejecutarlo");
  Check((await new RepositorioSeguridad(db,sp).ObtenerUsuarioPorIdAsync(12,default))?.Activo==true,"consulta de autenticación sin iniciar sesión ni alterar credenciales");
  Check((await new RepositorioHabitaciones(db,sp,new RepositorioCatalogoHabitaciones(db,sp)).ListarGestionAsync(new(IdEdificio:1,Piso:3),default)).Total==10,"gestión de habitaciones y filtros");
  Console.WriteLine($"Backend: {count} comprobaciones de lectura correctas. No se modificaron datos.");return count;
 }
 public static async Task ReadEntity<T>(HotelDbContext db)where T:class{await db.Set<T>().AsNoTracking().Take(1).ToListAsync();}
}
