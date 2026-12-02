using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Security.Cryptography;
using Hotel.AccesoDatos.Contexto;
using Hotel.Api.Controllers;
using Hotel.Api.Habitaciones;
using Hotel.Api.Seguridad;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;

if (args.Contains("--integracion-seguridad"))
{
    await PruebasSeguridadSql.EjecutarAsync();
    return;
}

var comprobaciones = 0;
void Comprobar(bool condicion, string descripcion)
{
    if (!condicion) throw new InvalidOperationException(descripcion);
    comprobaciones++;
    Console.WriteLine($"OK: {descripcion}");
}

void Rechazar(Action accion, string descripcion)
{
    try { accion(); }
    catch (ExcepcionNegocio) { Comprobar(true, descripcion); return; }
    throw new InvalidOperationException(descripcion);
}

Comprobar(ServicioHabitaciones.Version("AAAAAAAAAAE=").Length == 8, "ROWVERSION acepta ocho bytes en Base64");
Rechazar(() => ServicioHabitaciones.Version("invalida"), "Rechaza Base64 inválido");
Rechazar(() => ServicioHabitaciones.Version("AQ=="), "Rechaza versiones con longitud incorrecta");

var opciones = new DbContextOptionsBuilder<HotelDbContext>()
    .UseSqlServer("Server=localhost;Database=NO_USADA;Integrated Security=True;TrustServerCertificate=True").Options;
using (var db = new HotelDbContext(opciones))
{
    var habitacion = db.Model.FindEntityType(typeof(Habitacion))!;
    Comprobar(habitacion.FindProperty(nameof(Habitacion.RowVer))!.IsConcurrencyToken, "EF reconoce ROWVERSION como token de concurrencia");
    Comprobar(habitacion.FindProperty("PrecioNoche") is null, "La tarifa permanece exclusivamente en el tipo");
    var foto = db.Model.FindEntityType(typeof(HabitacionFoto))!;
    Comprobar(foto.GetSchema() == "hab" && foto.GetTableName() == "HabitacionFoto", "EF mapea la ampliación al esquema aprobado");
    Comprobar(foto.GetForeignKeys().Single().PrincipalEntityType.ClrType == typeof(Habitacion), "La fotografía referencia a la habitación");
    var consulta = db.Habitacion.Where(h => h.IdPisoNavigation.IdEdificio == 1 && h.IdPisoNavigation.Numero == 3)
        .OrderBy(h => h.Codigo).Skip(12).Take(12).ToQueryString();
    Comprobar(consulta.Contains("OFFSET") && consulta.Contains("FETCH NEXT"), "SQL Server recibe filtros y paginación sin cargar el inventario completo");
}

var tipoController = typeof(HabitacionesController);
Comprobar(tipoController.GetMethod("Obtener")!.GetCustomAttributes<PermisoAttribute>().Any(), "Las consultas exigen permiso del módulo");
foreach (var nombre in new[] { "Crear", "Editar", "AgregarFoto", "Principal", "EliminarFoto" })
{
    var metodo = tipoController.GetMethod(nombre)!;
    Comprobar(metodo.GetCustomAttributes<PermisoAttribute>().Any(), $"{nombre} exige permiso de escritura explícito");
    Comprobar(!metodo.GetCustomAttributes<AllowAnonymousAttribute>().Any(), $"{nombre} nunca admite acceso anónimo");
}

var almacen = new AlmacenFotos(new EntornoPrueba(), new ConfigurationBuilder().Build());
Rechazar(() => almacen.Ruta("../secreto.jpg"), "Rechaza traversal en referencias de fotografías");
Rechazar(() => almacen.Ruta("C:\\secreto.jpg"), "Rechaza rutas absolutas del cliente");
var archivo = new FormFile(new MemoryStream(new byte[20]), 0, 20, "archivo", "foto.png")
{
    Headers = new HeaderDictionary(), ContentType = "image/png"
};
try
{
    await almacen.GuardarAsync(archivo, CancellationToken.None);
    throw new InvalidOperationException("Aceptó un archivo sin firma PNG.");
}
catch (ExcepcionNegocio) { Comprobar(true, "Rechaza una extensión y MIME que no corresponden a la firma"); }

// Prueba HTTP real sin SQL Server: las peticiones deben rechazarse antes de acceder a datos.
var raiz = new DirectoryInfo(AppContext.BaseDirectory);
while (raiz is not null && !File.Exists(Path.Combine(raiz.FullName, "Hotel.slnx"))) raiz = raiz.Parent;
if (raiz is null) throw new InvalidOperationException("Ejecute las pruebas dentro del repositorio.");
var configuracion = AppContext.BaseDirectory.Contains("Release") ? "Release" : "Debug";
var api = Path.Combine(raiz.FullName, "Hotel.Api", "bin", configuracion, "net10.0", "Hotel.Api.dll");
var reservaPuerto = new TcpListener(IPAddress.Loopback, 0);
reservaPuerto.Start();
var puerto = ((IPEndPoint)reservaPuerto.LocalEndpoint).Port;
reservaPuerto.Stop();
var inicio = new ProcessStartInfo("dotnet")
{
    WorkingDirectory = Path.Combine(raiz.FullName, "Hotel.Api"),
    UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true,
    CreateNoWindow = true
};
inicio.ArgumentList.Add(api);
inicio.Environment["ASPNETCORE_ENVIRONMENT"] = "Production";
inicio.Environment["DOTNET_ENVIRONMENT"] = "Production";
inicio.Environment["Proxy__Habilitado"] = "true";
inicio.Environment["Proxy__ProxiesConocidos__0"] = "127.0.0.1";
inicio.Environment["AllowedHosts"] = "127.0.0.1";
inicio.Environment["Mantenimiento__Habilitado"] = "false";
inicio.Environment["ASPNETCORE_URLS"] = $"http://127.0.0.1:{puerto}";
inicio.Environment["ConnectionStrings__HotelDB"] = "Server=127.0.0.1,1;Database=NO_USADA;Integrated Security=True;Connect Timeout=1;TrustServerCertificate=True";
inicio.Environment["Jwt__Clave"] = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
using var proceso = Process.Start(inicio) ?? throw new InvalidOperationException("No se pudo iniciar la API de pruebas.");
proceso.BeginOutputReadLine();
proceso.BeginErrorReadLine();
try
{
    using var cliente = new HttpClient { BaseAddress = new Uri($"http://127.0.0.1:{puerto}"), Timeout = TimeSpan.FromSeconds(5) };
    cliente.DefaultRequestHeaders.Add("X-Forwarded-Proto", "https");
    var listo = false;
    for (var intento = 0; intento < 40 && !proceso.HasExited; intento++)
    {
        try
        {
            using var respuesta = await cliente.GetAsync("/api/habitaciones");
            listo = respuesta.StatusCode == HttpStatusCode.Unauthorized;
            if (listo) break;
        }
        catch (HttpRequestException) { }
        await Task.Delay(200);
    }
    Comprobar(listo, "La API inicia y protege las consultas sin acceder a SQL Server");
    var rutas = new (HttpMethod Metodo, string Ruta)[]
    {
        (HttpMethod.Get, "/api/habitaciones/catalogos"),
        (HttpMethod.Get, "/api/habitaciones/1"),
        (HttpMethod.Post, "/api/habitaciones"),
        (HttpMethod.Put, "/api/habitaciones/1"),
        (HttpMethod.Post, "/api/habitaciones/1/fotos"),
        (HttpMethod.Put, "/api/habitaciones/1/fotos/1/principal"),
        (HttpMethod.Delete, "/api/habitaciones/1/fotos/1"),
        (HttpMethod.Get, "/api/habitaciones/1/fotos/1/archivo"),
        (HttpMethod.Get, "/api/perfil"),
        (HttpMethod.Put, "/api/perfil"),
        (HttpMethod.Put, "/api/perfil/usuario"),
        (HttpMethod.Post, "/api/perfil/foto"),
        (HttpMethod.Get, "/api/perfil/foto")
    };
    foreach (var (metodo, ruta) in rutas)
    {
        using var peticion = new HttpRequestMessage(metodo, ruta);
        using var respuesta = await cliente.SendAsync(peticion);
        Comprobar(respuesta.StatusCode == HttpStatusCode.Unauthorized, $"HTTP {metodo} {ruta}: 401 sin sesión");
    }
    using var inicializar = await cliente.PostAsync("/api/auth/inicializar", null);
    Comprobar(inicializar.StatusCode == HttpStatusCode.NotFound, "La inicialización administrativa anónima queda retirada con 404");
}
finally
{
    if (!proceso.HasExited) proceso.Kill(entireProcessTree: true);
    await proceso.WaitForExitAsync();
}
Console.WriteLine($"{comprobaciones} comprobaciones correctas. No se modificó ninguna base de datos.");

sealed class EntornoPrueba : IWebHostEnvironment
{
    public string ApplicationName { get; set; } = "Hotel.Pruebas.Habitaciones";
    public string EnvironmentName { get; set; } = "Testing";
    public string ContentRootPath { get; set; } = AppContext.BaseDirectory;
    public string WebRootPath { get; set; } = AppContext.BaseDirectory;
    public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
}
