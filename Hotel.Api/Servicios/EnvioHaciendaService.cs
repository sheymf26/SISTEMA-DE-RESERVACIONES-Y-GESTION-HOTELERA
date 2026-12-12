using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.Api.Servicios;

//Envía a Hacienda (simulado) los comprobantes PENDIENTES cada cierto tiempo (por defecto cada 30 s).
//Cada comprobante se procesa por separado: si uno falla, los demás siguen y él se reintenta en la siguiente vuelta
public sealed class EnvioHaciendaService(
    IServiceScopeFactory scopes,
    IConfiguration configuracion,
    Hotel.Api.Notificaciones.CambiosNotificaciones cambios,
    ILogger<EnvioHaciendaService> log) : BackgroundService
{
    private const int LotePorVuelta = 20;

    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        if (!configuracion.GetValue("Hacienda:Habilitado", true))
        {
            log.LogInformation("Envío de comprobantes a Hacienda deshabilitado por configuración");
            return;
        }

        var intervalo = TimeSpan.FromSeconds(Math.Max(5, configuracion.GetValue("Hacienda:SegundosIntervalo", 30)));
        using var temporizador = new PeriodicTimer(intervalo);
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var hacienda = scope.ServiceProvider.GetRequiredService<ServicioHacienda>();
                foreach (var idFactura in await hacienda.ListarPorEnviarAsync(LotePorVuelta, ct))
                {
                    try
                    {
                        var r = await hacienda.ProcesarAsync(idFactura, ct);
                        cambios.Avisar();
                        log.LogInformation("Hacienda (simulado): comprobante {Consecutivo} {Estado}", r.Consecutivo, r.EstadoHacienda);
                    }
                    catch (Exception ex) when (ex is not OperationCanceledException)
                    {
                        log.LogError(ex, "Falló el envío a Hacienda del comprobante {IdFactura}", idFactura);
                    }
                }
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                log.LogError(ex, "Falló la revisión de comprobantes pendientes de Hacienda");
            }
        } while (await temporizador.WaitForNextTickAsync(ct));
    }
}
