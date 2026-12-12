using System.Text.Json;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Data.SqlClient;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;

[assembly: HostingStartup(typeof(Hotel.Laboratorio.InicioLaboratorio))]

namespace Hotel.Laboratorio;

// Solo se incorpora a las imágenes sintéticas del ensayo, nunca al Dockerfile productivo.
public sealed class InicioLaboratorio : IHostingStartup
{
    public void Configure(IWebHostBuilder builder)
    {
        if (Environment.GetEnvironmentVariable("HOTEL_LABORATORIO") != "aislado")
            throw new InvalidOperationException("Observador exclusivo del laboratorio aislado");
        builder.ConfigureServices(s => s.AddTransient<IStartupFilter, Observador>());
    }
}

public sealed class Observador(IConfiguration config) : IStartupFilter
{
    public Action<IApplicationBuilder> Configure(Action<IApplicationBuilder> next) => app =>
    {
        var quiet = config.GetValue<bool>("Despliegue:SoloSondas");
        app.ApplicationServices.GetRequiredService<IHostApplicationLifetime>().ApplicationStarted.Register(() =>
        {
            var types = app.ApplicationServices.GetServices<IHostedService>()
                .Select(s => s.GetType().FullName!).Order().ToArray();
            File.WriteAllText("/data/inicio-" + config["LAB_VERSION"] + ".json", JsonSerializer.Serialize(new
            {
                laboratorio = true, soloSondas = quiet, serviciosRegistrados = types,
                pid = Environment.ProcessId
            }));
        });
        app.Use(async (http, continuation) =>
        {
            if (http.Request.Path == "/health/ready" && config.GetValue<bool>("LAB_FAIL_READY"))
            {
                http.Response.StatusCode = 503;
                await http.Response.WriteAsJsonAsync(new { estado = "fallo_sintetico" });
                return;
            }
            // Nunca eludir el cierre real con las rutas exclusivas del ensayo.
            if (!quiet && http.Request.Path == "/lab/lento")
            {
                await using var sql = new SqlConnection(config.GetConnectionString("HotelDB"));
                await sql.OpenAsync();
                await using var cmd = new SqlCommand("INSERT lab.Solicitudes(Estado) OUTPUT inserted.Id VALUES('EN_CURSO')", sql);
                var id = Convert.ToInt32(await cmd.ExecuteScalarAsync());
                cmd.CommandText = "WAITFOR DELAY '00:00:08'; UPDATE lab.Solicitudes SET Estado='FINALIZADA' WHERE Id=@Id";
                cmd.Parameters.AddWithValue("@Id", id);
                await cmd.ExecuteNonQueryAsync();
                await http.Response.WriteAsJsonAsync(new { laboratorio = true, finalizada = true });
                return;
            }
            await continuation();
        });
        next(app);
    };
}
