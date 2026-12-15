using System.Collections.Concurrent;
using System.ComponentModel.DataAnnotations;
using System.Diagnostics;
using System.Net;
using System.Net.Http.Headers;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Seguridad;
using Hotel.LogicaNegocio.Validaciones;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Options;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using Microsoft.AspNetCore.Routing;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;

if (args.Contains("--publicacion-020")) { await PruebasPublicacion020.EjecutarAsync(args); return; }
if (args.Contains("--mantenimiento")) { await PruebasMantenimiento.EjecutarAsync(); return; }
if (args.Contains("--mantenimiento-localdb")) { await PruebasMantenimiento.EjecutarSqlLocalAsync(); return; }
var comprobaciones = ValidacionesFormularios.Ejecutar();
void Verificar(bool valido, string texto)
{
    if (!valido) throw new InvalidOperationException(texto);
    comprobaciones++;
    Console.WriteLine("OK: " + texto);
}

var clave = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
var jwt = new OpcionesJwt { Emisor = "Hotel.Api", Audiencia = "Hotel.Clientes", Clave = clave, MinutosVigencia = 15 };
var generador = new GeneradorTokensJwt(Options.Create(jwt));
var token = generador.GenerarAcceso(new UsuarioLogin
{
    IdUsuario = 1, NombreUsuario = "prueba-local-sin-sql", SecurityStamp = Guid.NewGuid(), Activo = true
});
var validacion = await new JsonWebTokenHandler().ValidateTokenAsync(token.Token, new TokenValidationParameters
{
    ValidIssuer = jwt.Emisor, ValidAudience = jwt.Audiencia,
    IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(clave)),
    ValidateIssuerSigningKey = true, ValidateLifetime = true, ValidAlgorithms = [SecurityAlgorithms.HmacSha256]
});
Verificar(validacion.IsValid, "El generador JWT conserva firma, emisor, audiencia y vigencia válidos");
var hasher = new HasherPasswordIdentity();
var password = Convert.ToHexString(RandomNumberGenerator.GetBytes(24));
var hash = hasher.Hashear(password);
Verificar(hash != password && hasher.Verificar(hash, password) && !hasher.Verificar(hash, password + "x"),
    "La contraseña se verifica mediante hash y rechaza valores incorrectos");
var cookie = new OpcionesSesionWeb { PermitirCookiesEntreSitios = true }.CrearCookie(DateTimeOffset.UtcNow.AddDays(1));
var http = new DefaultHttpContext();
http.Response.Cookies.Append(OpcionesSesionWeb.NombreCookie, "valor-de-prueba-no-real", cookie);
var setCookie = http.Response.Headers.SetCookie.ToString();
Verificar(cookie.HttpOnly && cookie.Secure && cookie.Path == "/api/auth" && cookie.SameSite == SameSiteMode.None &&
    setCookie.Contains("samesite=none", StringComparison.OrdinalIgnoreCase), "La cookie entre sitios conserva Secure, HttpOnly y ruta limitada");
Verificar(new OpcionesSesionWeb().CrearCookie(null).SameSite == SameSiteMode.Strict,
    "La sesión de desarrollo conserva SameSite=Strict");
var iban = new IbanCostaRicaAttribute();
Verificar(iban.IsValid("CR05 0152 0200 1026 2840 66") && iban.IsValid("CR06 0152 0200 1026 2840 66") &&
    !iban.IsValid("CR0501520200102628406A") && !iban.IsValid("CR050152020010262840"), "El IBAN costarricense valida CR + 20 dígitos");
var empleadoIbanInvalido = new DatosEmpleado(1, "MENSUAL", 100m, DateOnly.FromDateTime(DateTime.Today), "CR0501520200102628406A");
var pagoExcesivo = new Hotel.LogicaNegocio.Reservas.SolicitudPago("ABONO", "EFECTIVO", 10_000_000_000m);
var serviciosValidacion = new ServiceCollection();
serviciosValidacion.AddLogging();
serviciosValidacion.AddMvcCore().AddDataAnnotations();
using (var proveedor = serviciosValidacion.BuildServiceProvider())
{
    var contexto = new ActionContext(new DefaultHttpContext { RequestServices = proveedor }, new RouteData(), new ActionDescriptor());
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "", pagoExcesivo);
    Verificar(!contexto.ModelState.IsValid && contexto.ModelState.Values.SelectMany(v => v.Errors)
        .Any(e => e.ErrorMessage.Contains("límite numérico", StringComparison.Ordinal)),
        "MVC rechaza el pago excesivo con mensaje específico y sin error de metadatos");
    contexto.ModelState.Clear();
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "", empleadoIbanInvalido);
    Verificar(!contexto.ModelState.IsValid, "MVC rechaza el IBAN inválido del contrato de empleado");
    contexto.ModelState.Clear();
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "",
        new Hotel.LogicaNegocio.Aprobaciones.SolicitudDevolucionExcepcional(-1, "EFECTIVO", "Prueba"));
    Verificar(!contexto.ModelState.IsValid, "MVC rechaza devolución excepcional negativa");
    contexto.ModelState.Clear();
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "",
        new Hotel.LogicaNegocio.Reservas.SolicitudProcesoDevolucion("Prueba: usar máximo pendiente"));
    Verificar(contexto.ModelState.IsValid, "MVC permite omitir el monto para usar el máximo pendiente calculado por SQL");
    var fiscal = new Hotel.LogicaNegocio.Facturacion.DatosPerfilFiscal("Óscar 李", "CEDULA", "8-1234-5678", "551001",
        "1", "101", "10101", "+506", "2222-3333", "fiscal@example.invalid");
    contexto.ModelState.Clear();
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "", fiscal);
    Verificar(contexto.ModelState.IsValid, "MVC admite cédula física con prefijo 8, Unicode y formatos normalizables");
    foreach (var caso in new[] {
        fiscal with { Identificacion = "123" }, fiscal with { NombreRazonSocial = "Persona 24" },
        fiscal with { Correo = "correo incorrecto" }, fiscal with { Telefono = "123" }, fiscal with { CodigoActividad = "000000" } })
    {
        contexto.ModelState.Clear();
        proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "", caso);
        Verificar(!contexto.ModelState.IsValid, "MVC rechaza datos fiscales incompletos o inválidos antes de escribir SQL");
    }
    contexto.ModelState.Clear(); proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "",
        new Hotel.LogicaNegocio.Recepcion.SolicitudNoShow("Comprobación de ausencia registrada", 1000, 50));
    Verificar(contexto.ModelState.IsValid, "MVC acepta la confirmación de ausencia con el resumen revisado");
    foreach (var caso in new[] {
        new Hotel.LogicaNegocio.Recepcion.SolicitudNoShow("Comprobación de ausencia registrada", null, 50),
        new Hotel.LogicaNegocio.Recepcion.SolicitudNoShow("Corto", 1000, 50),
        new Hotel.LogicaNegocio.Recepcion.SolicitudNoShow("Comprobación de ausencia registrada", 1000, 101) })
    {
        contexto.ModelState.Clear(); proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "", caso);
        Verificar(!contexto.ModelState.IsValid, "MVC exige motivo, resumen revisado y porcentaje válido para ausencia");
    }
    contexto.ModelState.Clear();
    proveedor.GetRequiredService<IObjectModelValidator>().Validate(contexto, null, "",
        fiscal with { TipoIdentificacion = "JURIDICA", Identificacion = "3-101-A00001", NombreRazonSocial = "Empresa 24 東京" });
    Verificar(contexto.ModelState.IsValid, "MVC distingue la razón social jurídica del nombre de una persona física");
}

await using (var api = new ApiTemporal(clave))
{
    await api.IniciarAsync();
    using var vivo = await api.EnviarAsync("/health", reenviado: false);
    var cuerpo = await vivo.Content.ReadAsStringAsync();
    Verificar(vivo.StatusCode == HttpStatusCode.OK && cuerpo.Contains("\"estado\":\"ok\""), "Production inicia y /health responde sin configurar SQL");
    Verificar(vivo.Headers.CacheControl?.NoStore == true, "El estado no se almacena en caché");
    using var listo = await api.EnviarAsync("/health/ready", reenviado: false);
    cuerpo = await listo.Content.ReadAsStringAsync();
    Verificar(listo.StatusCode == HttpStatusCode.ServiceUnavailable && cuerpo.Contains("sin_configurar"),
        "La sonda de dependencias informa 503 y SQL sin configurar");
    using var heredado = await api.EnviarAsync("/api/salud");
    Verificar(heredado.StatusCode == HttpStatusCode.ServiceUnavailable &&
        !(await heredado.Content.ReadAsStringAsync()).Contains("baseDatos"), "El endpoint anterior se conserva sin divulgar nombres de base ni detalles internos");
    using var protegido = await api.EnviarAsync("/api/habitaciones");
    Verificar(protegido.StatusCode == HttpStatusCode.Unauthorized, "Habitaciones continúa rechazando el acceso anónimo");
    foreach (var rutaFiscal in new[] { "/api/clientes/1/datos-fiscales", "/api/mis-datos-fiscales" })
    {
        using var fiscalProtegido = await api.EnviarAsync(rutaFiscal);
        Verificar(fiscalProtegido.StatusCode == HttpStatusCode.Unauthorized, $"Los datos fiscales exigen autenticación: {rutaFiscal}");
    }
    using var territorioInvalido = await api.EnviarAsync("/api/territorio-fiscal?provincia=9");
    foreach (var rutaAvisos in new[] { "/api/notificaciones", "/api/notificaciones/resumen", "/api/notificaciones/estado", "/api/notificaciones/flujo", "/api/notificaciones/calendario?mes=2026-12-01" })
    {
        using var avisos = await api.EnviarAsync(rutaAvisos);
        Verificar(avisos.StatusCode == HttpStatusCode.Unauthorized, $"Los avisos privados exigen autenticación: {rutaAvisos}");
    }
    Verificar(territorioInvalido.StatusCode == HttpStatusCode.BadRequest, "La API rechaza códigos territoriales inválidos sin consultar SQL");
    foreach (var ruta in new[] { "/api/reportes/resumen", "/api/recepcion/panel?fecha=2026-12-06",
                                "/api/categorias-menu?incluirInactivas=true", "/api/productos-menu?incluirNoDisponibles=true",
                                "/api/mis-reservas/1/llaves", "/api/mis-reservas/1/vehiculos" })
    {
        using var modulo = await api.EnviarAsync(ruta);
        Verificar(modulo.StatusCode == HttpStatusCode.Unauthorized,
            $"GET {ruta}: la ruta existe y exige autenticación (401, no 404)");
    }
    foreach (var ruta in new[] { "/api/reservas/1/cancelacion", "/api/reservas/1/devolucion-cancelacion", "/api/recepcion/reservas/1/checkin", "/api/recepcion/reservas/1/no-show",
                                "/api/mis-reservas/1/pagos", "/api/mis-reservas/1/llaves/1", "/api/mis-reservas/1/vehiculos" })
    {
        using var financiero = await api.EnviarAsync(ruta, HttpMethod.Post, json: "{}");
        Verificar(financiero.StatusCode == HttpStatusCode.Unauthorized, $"POST {ruta}: exige autenticación antes de operar");
    }
    using var invalido = await api.EnviarAsync("/api/perfil", bearer: "token-no-valido");
    Verificar(invalido.StatusCode == HttpStatusCode.Unauthorized, "Un JWT inválido no permite consultar Mi perfil");
    using var firmado = await api.EnviarAsync("/api/perfil", bearer: token.Token);
    Verificar(firmado.StatusCode == HttpStatusCode.ServiceUnavailable, "Un JWT firmado no evade la consulta de sello y autorización en SQL");
    using var login = await api.EnviarAsync("/api/auth/login", HttpMethod.Post,
        origen: "https://sistema-del-hotel.web.app", json: "{\"login\":\"prueba-no-consultada\",\"password\":\"sin-sql\",\"origen\":\"WEB\"}");
    cuerpo = await login.Content.ReadAsStringAsync();
    Verificar(login.StatusCode == HttpStatusCode.ServiceUnavailable && cuerpo.Contains("SQL Server") &&
        !cuerpo.Contains("ConnectionString"), "El login informa la falta de SQL sin fingir una sesión ni exponer configuración");
    using var cors = await api.EnviarAsync("/api/auth/login", HttpMethod.Options,
        origen: "https://sistema-del-hotel.web.app", preflight: true);
    Verificar(cors.StatusCode == HttpStatusCode.NoContent &&
        cors.Headers.GetValues("Access-Control-Allow-Origin").Single() == "https://sistema-del-hotel.web.app" &&
        cors.Headers.GetValues("Access-Control-Allow-Credentials").Single() == "true", "CORS admite exclusivamente el origen Firebase configurado con credenciales");
    using var otro = await api.EnviarAsync("/api/auth/login", HttpMethod.Options,
        origen: "https://otro.example", preflight: true);
    Verificar(!otro.Headers.Contains("Access-Control-Allow-Origin"), "CORS no concede acceso a un origen ajeno");
    using var local = await api.EnviarAsync("/api/auth/login", HttpMethod.Options,
        origen: "http://localhost:4200", preflight: true);
    Verificar(!local.Headers.Contains("Access-Control-Allow-Origin"), "Production no hereda los orígenes HTTP de desarrollo");
    using var csrf = await api.EnviarAsync("/api/auth/refrescar", HttpMethod.Post,
        origen: "https://otro.example", cookie: true, json: "{}");
    Verificar(csrf.StatusCode == HttpStatusCode.Forbidden, "Una cookie no permite renovar desde un origen no autorizado");
    using var sinOrigen = await api.EnviarAsync("/api/auth/refrescar", HttpMethod.Post, cookie: true, json: "{}");
    Verificar(sinOrigen.StatusCode == HttpStatusCode.Forbidden, "La renovación mediante cookie requiere un origen explícito");
    using var directo = await api.EnviarAsync("/api/perfil", reenviado: false);
    Verificar((int)directo.StatusCode == 308 && directo.Headers.Location?.Scheme == "https", "La API redirige HTTP a HTTPS cuando no recibe un protocolo reenviado válido");
    using var inicializar = await api.EnviarAsync("/api/auth/inicializar", HttpMethod.Post);
    Verificar(inicializar.StatusCode == HttpStatusCode.NotFound, "No se reactiva el aprovisionamiento administrativo anónimo");
}

await using (var api = new ApiTemporal(clave, new() { ["Proxy__ProxiesConocidos__0"] = "192.0.2.1" }))
{
    await api.IniciarAsync();
    using var respuesta = await api.EnviarAsync("/api/perfil");
    Verificar((int)respuesta.StatusCode == 308, "El protocolo reenviado de un proxy desconocido se ignora");
}
await using (var api = new ApiTemporal(clave, new()
{
    ["Proxy__Habilitado"] = "false", ["ASPNETCORE_URLS"] = null, ["PORT"] = "{puerto}"
}))
{
    await api.IniciarAsync();
    using var respuesta = await api.EnviarAsync("/health", reenviado: false);
    Verificar(respuesta.StatusCode == HttpStatusCode.OK, "PORT configura el puerto del proceso sin requerir un proxy para la sonda interna");
}
var secretoSqlPrueba = Convert.ToHexString(RandomNumberGenerator.GetBytes(24));
await using (var api = new ApiTemporal(clave, new()
{
    ["ConnectionStrings__HotelDB"] = "Server=127.0.0.1,1;Database=NO_EXISTE_PRUEBA;User ID=prueba;Password=" + secretoSqlPrueba + ";Connect Timeout=1;Encrypt=True;"
}))
{
    await api.IniciarAsync();
    using var respuesta = await api.EnviarAsync("/health/ready", reenviado: false);
    var contenido = await respuesta.Content.ReadAsStringAsync();
    Verificar(respuesta.StatusCode == HttpStatusCode.ServiceUnavailable && contenido.Contains("no_disponible") &&
        !contenido.Contains(secretoSqlPrueba) && !contenido.Contains("127.0.0.1,1") && !contenido.Contains("NO_EXISTE_PRUEBA"),
        "SQL inaccesible devuelve 503 sin cadena, credenciales ni errores internos");
}
await using (var api = new ApiTemporal(clave, new()
{
    ["ASPNETCORE_ENVIRONMENT"] = "Development", ["DOTNET_ENVIRONMENT"] = "Development",
    ["ConnectionStrings__HotelDB"] = "Server=127.0.0.1,1;Database=NO_USADA;Integrated Security=True;Connect Timeout=1"
}))
{
    await api.IniciarAsync();
    using var cors = await api.EnviarAsync("/api/auth/login", HttpMethod.Options, origen: "http://localhost:4200", preflight: true);
    Verificar(cors.Headers.GetValues("Access-Control-Allow-Origin").Single() == "http://localhost:4200",
        "Development conserva el origen local autorizado de Angular");
}
foreach (var caso in new[]
{
    new Dictionary<string,string?> { ["Proxy__ProxiesConocidos__0"] = null },
    new Dictionary<string,string?> { ["ASPNETCORE_FORWARDEDHEADERS_ENABLED"] = "true" },
    new Dictionary<string,string?> { ["Proxy__ProxiesConocidos__0"] = null, ["Proxy__RedesConocidas__0"] = "0.0.0.0/0" },
    new Dictionary<string,string?> { ["Jwt__Clave"] = "" },
    new Dictionary<string,string?> { ["Cors__OrigenesProduccion__0"] = "*" }
})
{
    await using var api = new ApiTemporal(clave, caso);
    Verificar(await api.RechazaInicioAsync(), "Una configuración insegura de proxy o una clave JWT ausente impide el arranque");
}
Console.WriteLine($"{comprobaciones} comprobaciones aprobadas. No se conectó con HotelDB ni se modificó SQL Server.");

sealed class ApiTemporal : IAsyncDisposable
{
    private readonly Process proceso;
    private readonly HttpClient cliente;
    private readonly ConcurrentQueue<string> salida = new();

    public ApiTemporal(string clave, Dictionary<string,string?>? cambios = null)
    {
        var raiz = new DirectoryInfo(AppContext.BaseDirectory);
        while (raiz is not null && !File.Exists(Path.Combine(raiz.FullName, "Hotel.slnx"))) raiz = raiz.Parent;
        if (raiz is null) throw new InvalidOperationException("Falta la raíz del repositorio.");
        var configuracion = AppContext.BaseDirectory.Contains("Release") ? "Release" : "Debug";
        var api = Path.Combine(raiz.FullName, "Hotel.Api", "bin", configuracion, "net10.0", "Hotel.Api.dll");
        var puertoTemporal = new TcpListener(IPAddress.Loopback, 0);
        puertoTemporal.Start();
        var puerto = ((IPEndPoint)puertoTemporal.LocalEndpoint).Port;
        puertoTemporal.Stop();
        var inicio = new ProcessStartInfo("dotnet")
        {
            WorkingDirectory = Path.Combine(raiz.FullName, "Hotel.Api"),
            UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true
        };
        inicio.ArgumentList.Add(api);
        foreach (var key in inicio.Environment.Keys.Where(k => k.StartsWith("Proxy__") || k.StartsWith("Cors__") ||
            k.StartsWith("ConnectionStrings__") || k.StartsWith("Jwt__") || k == "PORT" ||
            k.Contains("FORWARDEDHEADERS_ENABLED") || k == "ForwardedHeaders_Enabled").ToArray())
            inicio.Environment.Remove(key);
        inicio.Environment["ASPNETCORE_ENVIRONMENT"] = "Production";
        inicio.Environment["DOTNET_ENVIRONMENT"] = "Production";
        inicio.Environment["ASPNETCORE_URLS"] = $"http://127.0.0.1:{puerto}";
        inicio.Environment["ConnectionStrings__HotelDB"] = "";
        inicio.Environment["Jwt__Clave"] = clave;
        inicio.Environment["Mantenimiento__Habilitado"] = "false";
        inicio.Environment["Proxy__Habilitado"] = "true";
        inicio.Environment["Proxy__ProxiesConocidos__0"] = "127.0.0.1";
        inicio.Environment["AllowedHosts"] = "127.0.0.1";
        if (cambios is not null)
            foreach (var (key, value) in cambios)
                if (value is null) inicio.Environment.Remove(key);
                else inicio.Environment[key] = value.Replace("{puerto}", puerto.ToString());
        proceso = new Process { StartInfo = inicio };
        proceso.OutputDataReceived += (_, e) => { if (e.Data is not null) salida.Enqueue(e.Data); };
        proceso.ErrorDataReceived += (_, e) => { if (e.Data is not null) salida.Enqueue(e.Data); };
        cliente = new HttpClient(new HttpClientHandler { AllowAutoRedirect = false, UseCookies = false })
        {
            BaseAddress = new Uri($"http://127.0.0.1:{puerto}"), Timeout = TimeSpan.FromSeconds(8)
        };
    }

    private void Iniciar()
    {
        proceso.Start();
        proceso.BeginOutputReadLine();
        proceso.BeginErrorReadLine();
    }

    public async Task IniciarAsync()
    {
        Iniciar();
        for (var i = 0; i < 50 && !proceso.HasExited; i++)
        {
            try { using var r = await cliente.GetAsync("/health"); if (r.StatusCode == HttpStatusCode.OK) return; }
            catch (HttpRequestException) { }
            await Task.Delay(100);
        }
        throw new InvalidOperationException("La API temporal no inició correctamente.");
    }

    public async Task<bool> RechazaInicioAsync()
    {
        Iniciar();
        using var limite = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        try { await proceso.WaitForExitAsync(limite.Token); return proceso.ExitCode != 0; }
        catch (OperationCanceledException) { return false; }
    }

    public Task<HttpResponseMessage> EnviarAsync(string ruta, HttpMethod? metodo = null,
        string? origen = null, bool cookie = false, bool reenviado = true, bool preflight = false,
        string? json = null, string? bearer = null)
    {
        var request = new HttpRequestMessage(metodo ?? HttpMethod.Get, ruta);
        if (reenviado) request.Headers.Add("X-Forwarded-Proto", "https");
        if (origen is not null) request.Headers.Add("Origin", origen);
        if (cookie) request.Headers.Add("Cookie", OpcionesSesionWeb.NombreCookie + "=valor-no-real");
        if (preflight)
        {
            request.Headers.Add("Access-Control-Request-Method", "POST");
            request.Headers.Add("Access-Control-Request-Headers", "content-type,authorization,ngsw-bypass");
        }
        if (json is not null) request.Content = new StringContent(json, Encoding.UTF8, "application/json");
        if (bearer is not null) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", bearer);
        return cliente.SendAsync(request);
    }

    public async ValueTask DisposeAsync()
    {
        if (!proceso.HasExited) proceso.Kill(entireProcessTree: true);
        await proceso.WaitForExitAsync();
        proceso.Dispose();
        cliente.Dispose();
    }
}
