using Hotel.AccesoDatos.Contexto;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

// Solo lecturas. Se ejecuta ANTES de parar la versión funcional; nunca migra.
var stage="configuracion";
try
{
    var value=Environment.GetEnvironmentVariable("ConnectionStrings__HotelDB")??throw new Exception();
    var config=new SqlConnectionStringBuilder(value);
    if(config.InitialCatalog!="HotelDB"||!config.DataSource.Contains("hotel-sql-progra-2026.database.windows.net",StringComparison.OrdinalIgnoreCase)||config.TrustServerCertificate||config.Encrypt==SqlConnectionEncryptOption.Optional)throw new Exception();
    stage="conexion";
    await using var sql=new SqlConnection(value);await sql.OpenAsync();
    stage="lectura_habitaciones";
    await using var db=new HotelDbContext(new DbContextOptionsBuilder<HotelDbContext>().UseSqlServer(sql).Options);
    // Materializa una habitación para comprobar columnas/tipos del modelo nuevo.
    await db.Habitacion.AsNoTracking().Take(1).ToListAsync();
    if(await db.Habitacion.CountAsync()!=240)throw new Exception();
    Console.WriteLine("Lectura EF de habitaciones compatible; 240 habitaciones. No se escribieron datos. El contrato de versión se comprueba en el host.");
}
catch(Exception error)
{
    Console.Error.WriteLine($"Comprobación fallida en {stage}; tipo {error.GetType().Name}; código SQL {(error as SqlException)?.Number}. No se ejecutaron migraciones ni escrituras; conservar versión anterior.");
    Environment.ExitCode=1;
}
