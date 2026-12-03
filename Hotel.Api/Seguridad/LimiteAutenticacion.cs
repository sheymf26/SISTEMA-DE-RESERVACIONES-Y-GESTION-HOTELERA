using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Hotel.Api.Seguridad;

//Límite de peticiones por IP en los endpoints anónimos de autenticación (login, refrescar, registro, recuperar y restablecer).
//Complementa el bloqueo por intentos fallidos de la BD: este frena el volumen aunque las contraseñas cambien de cuenta en cuenta.
//Uso: [EnableRateLimiting(LimiteAutenticacion.Politica)]
public static class LimiteAutenticacion
{
    public const string Politica = "autenticacion";

    public static IServiceCollection AgregarLimiteAutenticacion(this IServiceCollection services, IConfiguration configuracion)
    {
        var porMinuto = Math.Max(1, configuracion.GetValue("LimiteAutenticacion:PeticionesPorMinuto", 20));
        services.AddRateLimiter(o =>
        {
            o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
            o.AddPolicy(Politica, http => RateLimitPartition.GetFixedWindowLimiter(
                http.Connection.RemoteIpAddress?.ToString() ?? "desconocida",
                _ => new FixedWindowRateLimiterOptions { PermitLimit = porMinuto, Window = TimeSpan.FromMinutes(1), QueueLimit = 0 }));
            o.OnRejected = async (contexto, ct) =>
            {
                if (contexto.Lease.TryGetMetadata(MetadataName.RetryAfter, out var espera))
                    contexto.HttpContext.Response.Headers.RetryAfter = ((int)espera.TotalSeconds).ToString();
                await contexto.HttpContext.Response.WriteAsJsonAsync(new ProblemDetails
                {
                    Status = StatusCodes.Status429TooManyRequests,
                    Title = "Demasiadas solicitudes",
                    Detail = "Se hicieron demasiadas solicitudes desde esta conexión. Espere un minuto e intente de nuevo."
                }, options: null, contentType: "application/problem+json", cancellationToken: ct);
            };
        });
        return services;
    }
}
