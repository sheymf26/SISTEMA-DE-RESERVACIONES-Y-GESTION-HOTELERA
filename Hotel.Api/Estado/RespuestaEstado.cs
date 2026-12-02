using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Hotel.Api.Estado;

public static class RespuestaEstado
{
    public static object Crear(HealthReport report) => new
    {
        estado = report.Status == HealthStatus.Healthy ? "ok" : "no_disponible",
        dependencias = report.Entries.ToDictionary(e => e.Key, e =>
            e.Value.Status == HealthStatus.Healthy ? "disponible"
                : e.Value.Description == "sin_configurar" ? "sin_configurar" : "no_disponible")
    };

    public static Task EscribirAsync(HttpContext http, HealthReport report)
    {
        http.Response.Headers.CacheControl = "no-store";
        return http.Response.WriteAsJsonAsync(Crear(report), cancellationToken: http.RequestAborted);
    }
}
