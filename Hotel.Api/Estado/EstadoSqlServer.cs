using Hotel.AccesoDatos.Contexto;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Hotel.Api.Estado;

public sealed class EstadoSqlServer(IConfiguration config, IServiceScopeFactory scopes) : IHealthCheck
{
    // SqlClient puede esperar la confirmación de cancelación si el servidor queda
    // suspendido. Una única consulta conserva sus recursos hasta terminar: las
    // siguientes sondas fallan cerradas, sin acumular conexiones en la VM de 1 GB.
    private static readonly SemaphoreSlim ConsultaEnCurso = new(1, 1);

    public async Task<HealthCheckResult> CheckHealthAsync(
        HealthCheckContext context, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(config.GetConnectionString("HotelDB")))
            return HealthCheckResult.Unhealthy("sin_configurar");
        using var limite = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        limite.CancelAfter(TimeSpan.FromSeconds(3));
        if (!ConsultaEnCurso.Wait(0))
            return HealthCheckResult.Unhealthy("no_disponible");
        try
        {
            var disponible = await ConsultarAsync(limite.Token).WaitAsync(limite.Token);
            return disponible ? HealthCheckResult.Healthy() : HealthCheckResult.Unhealthy("no_disponible");
        }
        catch (Exception) when (!cancellationToken.IsCancellationRequested)
        {
            return HealthCheckResult.Unhealthy("no_disponible");
        }
    }

    private async Task<bool> ConsultarAsync(CancellationToken cancellationToken)
    {
        try
        {
            // La tarea es propietaria del scope incluso si vence la espera HTTP.
            await using var scope = scopes.CreateAsyncScope();
            var db = scope.ServiceProvider.GetRequiredService<HotelDbContext>();
            var file=Path.Combine(AppContext.BaseDirectory,"esquema-minimo.txt");
            if(!int.TryParse(await File.ReadAllTextAsync(file,cancellationToken),out var required) || required<11)
                return false;
            // El protocolo de transición preparado es 013–018, aunque el archivo local
            // conserve el contrato de 012 hasta que el administrador confirme Azure 018.
            if(Hotel.Api.Despliegue.CierreOperativo.SoloSondas(config))
            {
                if(!int.TryParse(Environment.GetEnvironmentVariable("HOTEL_ESQUEMA_REQUERIDO"),out var transition) || transition<18 || transition<required)
                    return false;
                required=transition;
            }
            // EXEC sin composición: rol_api conserva su restricción de lectura directa.
            var registered=await db.Database.SqlQuery<int>($"EXEC res.sp_VerificarEsquemaAplicacion @VersionRequerida={required}").ToListAsync(cancellationToken);
            return registered.Count==1 && registered[0]==required;
        }
        catch (Exception)
        {
            return false;
        }
        finally { ConsultaEnCurso.Release(); }
    }
}
