using Hotel.AccesoDatos.Contexto;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using System.Diagnostics;
using System.Text.Json;

// Solo lecturas. Se ejecuta ANTES de parar la versión funcional; nunca migra.
var stage="configuracion";
var watch=Stopwatch.StartNew();
try
{
    var value=Environment.GetEnvironmentVariable("ConnectionStrings__HotelDB")??throw new InvalidOperationException();
    var config=new SqlConnectionStringBuilder(value);
    if(config.InitialCatalog!="HotelDB"||!config.DataSource.Contains("hotel-sql-progra-2026.database.windows.net",StringComparison.OrdinalIgnoreCase)||config.TrustServerCertificate||config.Encrypt==SqlConnectionEncryptOption.Optional)throw new InvalidOperationException();
    stage="conexion";
    await using var sql=new SqlConnection(value);await sql.OpenAsync();
    stage="esquema";
    if (!int.TryParse(Environment.GetEnvironmentVariable("HOTEL_ESQUEMA_REQUERIDO"), out var required) || required < 11 || required > 999999)
        throw new InvalidOperationException();
    await using (var check=new SqlCommand("res.sp_VerificarEsquemaAplicacion",sql) { CommandType=System.Data.CommandType.StoredProcedure })
    {
        check.Parameters.AddWithValue("@VersionRequerida",required);
        if(Convert.ToInt32(await check.ExecuteScalarAsync())!=required) throw new InvalidDataException();
    }
    stage="lectura_habitaciones";
    await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
    // Materializa una habitación para comprobar columnas/tipos del modelo nuevo.
    await db.Habitacion.AsNoTracking().Take(1).ToListAsync();
    if(await db.Habitacion.CountAsync()!=240)throw new InvalidDataException();
    Console.WriteLine($"Lectura EF de habitaciones compatible; 240 habitaciones; duración {watch.ElapsedMilliseconds} ms. No se escribieron datos. El contrato de versión se comprueba en el host.");
}
catch(Exception error)
{
    SqlException? sql=null;
    for(Exception? current=error;current is not null;current=current.InnerException)
        if(current is SqlException found){sql=found;break;}
    // Protocolo cerrado: nunca serializar Message, StackTrace, configuración o entorno.
    Console.Error.WriteLine("HOTEL_PREFLIGHT_RESULT="+JsonSerializer.Serialize(new
    {
        etapa=stage,
        tipo=error.GetType().Name,
        numero_sql=sql?.Number,
        duracion_ms=watch.ElapsedMilliseconds
    }));
    Environment.ExitCode=1;
}
