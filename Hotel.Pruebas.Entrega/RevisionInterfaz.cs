using System.Data;
using System.Diagnostics;
using System.Net;
using System.Security.Cryptography;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.AccesoDatos.Repositorios;
using Hotel.Api.Seguridad;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Logging;

// Servidor de pruebas visuales, exclusivamente sobre la copia fija. No forma parte de Hotel.Api.
internal static class RevisionInterfaz
{
    public static async Task EjecutarAsync(SqlConnection sql, HotelDbContext db, string root)
    {
        const string connection = @"Server=(localdb)\HotelFiscalCodex;Database=HotelDB;Integrated Security=True;Encrypt=False;Application Name=HotelRevisionVisual";
        if (sql.DataSource != @"(localdb)\HotelFiscalCodex" || await sql.ExecuteScalarAsync<int>("SELECT SERVERPROPERTY('IsLocalDB')") != 1 || await sql.ExecuteScalarAsync<int>("SELECT MAX(Version) FROM dbo.VersionEsquema") != 18)
            throw new InvalidOperationException("La revisión visual exige la copia aislada con esquema 018.");
        var position = await sql.ExecuteScalarAsync<int>("SELECT TOP(1) IdPuesto FROM rh.Puesto WHERE Activo=1 ORDER BY IdPuesto");
        var people = new List<(string Role, string Login, string Password)>();
        foreach (var role in new[] { "JEFE", "COCINERO", "COCINERO" })
        {
            var suffix = Guid.NewGuid().ToString("N")[..10].ToUpperInvariant(); var login = "visual_" + suffix;
            var password = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)) + "a1";
            var id = await new RepositorioPlanilla(db, new EjecutorSp(db)).RegistrarEmpleadoAsync(new(new("PASAPORTE", "V" + suffix, "Prueba", "Interfaz", suffix + "@example.invalid"), new(position, "MENSUAL", 100000, DateOnly.FromDateTime(DateTime.UtcNow.AddHours(-6)))), 12, default);
            var args = new DynamicParameters(new { IdPersona = id, NombreUsuario = login, PasswordHash = new HasherPasswordIdentity().Hashear(password), CodigoRol = role, IdUsuarioAdmin = 12 });
            args.Add("IdUsuario", dbType: DbType.Int32, direction: ParameterDirection.Output);
            await sql.ExecuteAsync("seg.sp_CrearUsuario", args, commandType: CommandType.StoredProcedure);
            await sql.ExecuteAsync("UPDATE seg.Usuario SET DebeCambiarPassword=0 WHERE IdUsuario=@id", new { id = args.Get<int>("IdUsuario") });
            people.Add((role, login, password));
        }
        var start = new ProcessStartInfo("dotnet") { WorkingDirectory = Path.Combine(root, "Hotel.Api"), UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true };
        start.ArgumentList.Add(Path.Combine(root, "Hotel.Api/bin/Release/net10.0/Hotel.Api.dll"));
        foreach (var k in start.Environment.Keys.Where(k => k.StartsWith("ConnectionStrings__") || k.StartsWith("Jwt__") || k.StartsWith("Cors__") || k.StartsWith("Proxy__") || k.Contains("FORWARDEDHEADERS_ENABLED") || k == "PORT").ToArray()) start.Environment.Remove(k);
        foreach (var p in new Dictionary<string, string> {
            ["ASPNETCORE_ENVIRONMENT"]="Development",["DOTNET_ENVIRONMENT"]="Development",["ASPNETCORE_URLS"]="https://localhost:7246",
            ["ConnectionStrings__HotelDB"]=connection,["Jwt__Clave"]=Convert.ToBase64String(RandomNumberGenerator.GetBytes(48)),["Jwt__Emisor"]="Hotel.Api",["Jwt__Audiencia"]="Hotel.Clientes",
            ["Cors__Origenes__0"]="http://localhost:4300",["Cors__Origenes__1"]="http://localhost:4200",["Mantenimiento__Habilitado"]="false",["Hacienda__Habilitado"]="false",["Correo__Habilitado"]="false",["Notificaciones__Habilitado"]="true",["Proxy__Habilitado"]="false",["AllowedHosts"]="localhost",
            ["Logging__LogLevel__Default"]="Warning",["Logging__LogLevel__Microsoft.EntityFrameworkCore.Database.Command"]="None"
        }) start.Environment[p.Key] = p.Value;
        using var api = new Process { StartInfo = start }; api.OutputDataReceived += (_, _) => { }; api.ErrorDataReceived += (_, _) => { };
        api.Start(); api.BeginOutputReadLine(); api.BeginErrorReadLine();
        try
        {
            // Se utiliza el certificado de desarrollo ya existente; no se cambia la confianza del equipo.
            using var health = new HttpClient { Timeout = TimeSpan.FromSeconds(3) };
            var ready = false;
            for (var i = 0; i < 30 && !api.HasExited; i++)
            {
                try { using var r = await health.GetAsync("https://localhost:7246/health/ready"); if (r.IsSuccessStatusCode) { ready = true; break; } }
                catch (HttpRequestException) { }
                await Task.Delay(250);
            }
            if (!ready) throw new InvalidOperationException("La API aislada no confirmó /health/ready con TLS local válido.");
            var builder = WebApplication.CreateBuilder(new WebApplicationOptions { EnvironmentName = "Production" }); builder.Logging.ClearProviders();
            builder.WebHost.UseUrls("http://localhost:7351");
            await using var helper = builder.Build();
            helper.MapGet("/", (HttpContext ctx) => {
                ctx.Response.Headers.CacheControl = "no-store";
                return Results.Content("<!doctype html><meta charset=utf-8><title>Laboratorio aislado</title><h1>Solo LocalDB HotelFiscalCodex</h1><p>Cuentas efímeras de prueba; no son usuarios ni credenciales reales. Acceso habitual por el formulario Angular.</p>" + string.Join("", people.Select((p, i) => $"<section><h2>{p.Role} {i + 1}</h2><label>Usuario {i + 1}<input id='login-{i}' readonly value='{WebUtility.HtmlEncode(p.Login)}'></label><label>Clave de laboratorio {i + 1}<input id='password-{i}' type='password' readonly value='{WebUtility.HtmlEncode(p.Password)}'></label><button onclick=\"navigator.clipboard.writeText(document.getElementById('password-{i}').value)\">Copiar clave de laboratorio {i + 1}</button></section>")), "text/html");
            });
            Console.WriteLine("Laboratorio visual: API https://localhost:7246; frontend http://localhost:4300; acceso efímero http://localhost:7351. Solo LocalDB 018; correo y simulación fiscal automáticos deshabilitados.");
            await helper.RunAsync();
        }
        finally { if (!api.HasExited) api.Kill(true); await api.WaitForExitAsync(); }
    }
}
