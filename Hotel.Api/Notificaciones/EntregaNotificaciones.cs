using System.Security.Claims;
using System.Text.Json;
using Hotel.LogicaNegocio.Notificaciones;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Http.Features;
using Microsoft.Data.SqlClient;
using Microsoft.IdentityModel.JsonWebTokens;

namespace Hotel.Api.Notificaciones;

public sealed class EntregaNotificaciones(CambiosNotificaciones cambios, IServiceScopeFactory scopes, ILogger<EntregaNotificaciones> log)
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);
    public async Task EjecutarAsync(HttpContext http)
    {
        if (!int.TryParse(http.User.FindFirstValue(JwtRegisteredClaimNames.Sub), out var usuario)) { http.Response.StatusCode = 401; return; }
        var sello = http.User.FindFirstValue(ClaimsHotel.Sello);
        using var limite = CancellationTokenSource.CreateLinkedTokenSource(http.RequestAborted);
        // Rotar el flujo obliga a renovar el JWT; nunca se mantiene una conexión con credenciales vencidas.
        var duracion = TimeSpan.FromSeconds(90);
        if (long.TryParse(http.User.FindFirstValue(JwtRegisteredClaimNames.Exp), out var exp))
            duracion = TimeSpan.FromSeconds(Math.Min(90, Math.Max(0, exp - DateTimeOffset.UtcNow.ToUnixTimeSeconds())));
        if (duracion <= TimeSpan.Zero) { http.Response.StatusCode = 401; return; }
        limite.CancelAfter(duracion);
        var ct = limite.Token;
        CambiosNotificaciones.Suscripcion suscripcion;
        try { suscripcion = cambios.Suscribir(usuario); }
        catch (CambiosNotificaciones.LimiteConexionesException) { http.Response.StatusCode = 429; http.Response.Headers.RetryAfter = "15"; return; }
        using var liberar = suscripcion;
        var previo = "";
        try
        {
            while (!ct.IsCancellationRequested)
            {
                // Un scope corto por entrega: la conexión SQL no permanece abierta mientras esperamos.
                await using (var scope = scopes.CreateAsyncScope())
                {
                    var repo = scope.ServiceProvider.GetRequiredService<IRepositorioSeguridad>();
                    var estado = await repo.ObtenerEstadoSesionAsync(usuario, ct);
                    if (estado is not { Activo: true } || estado.SecurityStamp.ToString() != sello)
                    {
                        if (!http.Response.HasStarted) http.Response.StatusCode = 401;
                        else await http.Response.WriteAsync("event: revocada\ndata: {}\n\n", ct);
                        return;
                    }
                    var actual = await scope.ServiceProvider.GetRequiredService<IRepositorioNotificaciones>().EstadoEntregaAsync(usuario, ct);
                    var data = JsonSerializer.Serialize(actual, Json);
                    if (!http.Response.HasStarted)
                    {
                        http.Response.ContentType = "text/event-stream";
                        http.Response.Headers.CacheControl = "no-store";
                        http.Response.Headers["X-Accel-Buffering"] = "no";
                        http.Features.Get<IHttpResponseBodyFeature>()?.DisableBuffering();
                    }
                    if (data != previo) { await http.Response.WriteAsync("event: estado\ndata: " + data + "\n\n", ct); previo = data; }
                    else await http.Response.WriteAsync(": activo\n\n", ct);
                    await http.Response.Body.FlushAsync(ct);
                }
                // Recuperación periódica de cambios de otros procesos y del vencimiento de recordatorios.
                // Los cambios confirmados por esta API despiertan el flujo sin esperar este plazo.
                using var espera = CancellationTokenSource.CreateLinkedTokenSource(ct);
                espera.CancelAfter(TimeSpan.FromSeconds(15));
                try { await suscripcion.Lector.ReadAsync(espera.Token); await Task.Delay(80, ct); while (suscripcion.Lector.TryRead(out _)) { } }
                catch (OperationCanceledException) when (!ct.IsCancellationRequested) { }
            }
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested) { }
        catch (Exception e)
        {
            log.LogWarning("Entrega de avisos interrumpida. Tipo={Tipo}; CodigoSql={Codigo}", e.GetType().Name, (e as SqlException)?.Number);
            if (!http.Response.HasStarted) http.Response.StatusCode = e is SqlException { Number: 50100 } ? 403 : 503;
            else
            {
                try { await http.Response.WriteAsync(e is SqlException { Number: 50100 } ? "event: revocada\ndata: {}\n\n" : "event: interrumpida\ndata: {}\n\n", http.RequestAborted); }
                catch (Exception error) when (error is OperationCanceledException or IOException) { }
            }
        }
    }
}
