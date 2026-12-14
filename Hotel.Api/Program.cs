using Hotel.AccesoDatos;
using Hotel.Api.Errores;
using Hotel.Api.Seguridad;
using Hotel.Api.Servicios;
using Hotel.Api.Despliegue;
using Hotel.Api.Estado;
using Hotel.LogicaNegocio;
using Microsoft.AspNetCore.Diagnostics.HealthChecks;
using Microsoft.Extensions.Diagnostics.HealthChecks;
using Hotel.LogicaNegocio.Correo;
using Scalar.AspNetCore;

var aprovisionarJefe = args.Contains("--aprovisionar-jefe", StringComparer.Ordinal);
var interactivo = args.Contains("--interactivo", StringComparer.Ordinal);
var builder = WebApplication.CreateBuilder(args.Where(a => a is not ("--aprovisionar-jefe" or "--interactivo")).ToArray());
var origenes = builder.AgregarDespliegue();
var soloSondas = CierreOperativo.SoloSondas(builder.Configuration);
if (builder.Environment.IsProduction())
    builder.Logging.AddJsonConsole(o => { o.UseUtcTimestamp = true; o.TimestampFormat = "O"; });

//Cadena de conexión con la db bro, esta en desarrollo y preferiblemente vive en user secrets (no en git :v) cada uno debe configurar las suya
var cadenaConexion = builder.Configuration.GetConnectionString("HotelDB");
if (string.IsNullOrWhiteSpace(cadenaConexion) && builder.Environment.IsDevelopment())
    throw new InvalidOperationException(
        "Falta ConnectionStrings:HotelDB. Configúrela con: " +
        "dotnet user-secrets set \"ConnectionStrings:HotelDB\" \"Server=...;Database=HotelDB;Trusted_Connection=True;TrustServerCertificate=True\" --project Hotel.Api");

//Capas: acceso a datos, lógica de negocio y seguridad (JWT, permisos, usuario actual)
builder.Services.AddAccesoDatos(cadenaConexion);
builder.Services.AddLogicaNegocio();
builder.Services.AddScoped<Hotel.Api.Habitaciones.AlmacenFotos>();
builder.Services.AddSeguridad(builder.Configuration);
builder.Services.Configure<OpcionesSesionWeb>(builder.Configuration.GetSection("SesionWeb"));
builder.Services.AddHealthChecks()
    .AddCheck("proceso", () => HealthCheckResult.Healthy(), tags: ["live"])
    .AddCheck<EstadoSqlServer>("sql", tags: ["ready"]);

//Errores: todo sale como ProblemDetails; los THROW de la BD y las ExcepcionNegocio se traducen a 4xx
builder.Services.AddProblemDetails();
builder.Services.AddExceptionHandler<ManejadorErroresNegocio>();
builder.Services.AddExceptionHandler<ManejadorErroresSql>();

//Tareas en segundo plano: expirar reservas pendientes, no-show y abonos vencidos
if (!soloSondas) builder.Services.AddHostedService<MantenimientoReservasService>();
if (!soloSondas) builder.Services.AddHostedService<ProgramacionNotificacionesService>();
builder.Services.AddSingleton<Hotel.Api.Notificaciones.CambiosNotificaciones>();
builder.Services.AddScoped<Hotel.Api.Notificaciones.EntregaNotificaciones>();
//Envío de comprobantes a Hacienda (simulado)
if (!soloSondas) builder.Services.AddHostedService<EnvioHaciendaService>();
//Envío de la cola de correos (dbo.ColaCorreo): SMTP en producción, archivos .eml en desarrollo
builder.Services.Configure<OpcionesCorreo>(builder.Configuration.GetSection(OpcionesCorreo.Seccion));
builder.Services.AddScoped<IEnviadorCorreo, EnviadorCorreoSmtp>();
builder.Services.AddSingleton<IGeneradorPdfComprobante, ComprobantePdf>();
if (!soloSondas) builder.Services.AddHostedService<EnvioCorreosService>();

//Límite de peticiones por IP en login, registro y recuperación de contraseña (además del bloqueo por intentos fallidos)
builder.Services.AgregarLimiteAutenticacion(builder.Configuration);

//CORS: el front se sirve aparte (VS Code: Live Server / Vite) y AllowCredentials para la cookie del refresh token
const string PoliticaFront = "Front";
builder.Services.AddCors(o => o.AddPolicy(PoliticaFront, p => p
    .WithOrigins(origenes)
    .AllowAnyHeader()
    .AllowAnyMethod()
    .AllowCredentials()));

builder.Services.AddControllers();
builder.Services.AddOpenApi(o => o.AddDocumentTransformer<DocumentacionJwt>());

var app = builder.Build();
if (aprovisionarJefe)
{
    try
    {
        if (string.IsNullOrWhiteSpace(cadenaConexion))
            throw new InvalidOperationException("El aprovisionamiento requiere configurar SQL Server; no se creó ninguna cuenta.");
        await AprovisionamientoJefe.EjecutarAsync(app.Services, app.Configuration, app.Environment.IsDevelopment(), interactivo);
    }
    catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.DataAnnotations.ValidationException)
    {
        Console.Error.WriteLine(ex.Message);
        Environment.ExitCode = 1;
    }
    return;
}

app.UseExceptionHandler();
app.UseStatusCodePages();
if (builder.Configuration.GetValue<bool>("Proxy:Habilitado")) app.UseForwardedHeaders();
if (!app.Environment.IsDevelopment()) app.UseHsts();
app.UsarCierreOperativo(soloSondas);

if (app.Environment.IsDevelopment())
{
    app.MapOpenApi().AllowAnonymous();
    //Documentación navegable para el front: /scalar
    app.MapScalarApiReference(o => o.WithTitle("API del Hotel")).AllowAnonymous();
}

// Las sondas internas no necesitan TLS ni SQL; la API mantiene la redirección HTTPS.
app.UseWhen(context => !context.Request.Path.StartsWithSegments("/health"),
    branch => branch.UseHttpsRedirection());
app.UseCors(PoliticaFront);
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();
app.UseMiddleware<ControlOrigenSesion>();
app.Use(async (http, next) => {
    await next(http);
    if (http.Request.Path.StartsWithSegments("/api") &&
        !HttpMethods.IsGet(http.Request.Method) && !HttpMethods.IsHead(http.Request.Method) && !HttpMethods.IsOptions(http.Request.Method) &&
        http.Response.StatusCode is >= 200 and < 300)
        http.RequestServices.GetRequiredService<Hotel.Api.Notificaciones.CambiosNotificaciones>().Avisar();
});

app.MapHealthChecks("/health", new HealthCheckOptions
{
    Predicate = r => r.Tags.Contains("live"), ResponseWriter = RespuestaEstado.EscribirAsync
}).AllowAnonymous();
app.MapHealthChecks("/health/ready", new HealthCheckOptions
{
    Predicate = r => r.Tags.Contains("ready"), ResponseWriter = RespuestaEstado.EscribirAsync
}).AllowAnonymous();
app.MapControllers();

app.Run();
