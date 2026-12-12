using Hotel.LogicaNegocio.Reservas;

namespace Hotel.Api.Servicios;

//Ejecuta res.sp_MantenimientoReservas cada cierto tiempo (por defecto cada minuto):
//expira reservas pendientes sin anticipo y marca abonos vencidos. La ausencia requiere confirmación de Recepción (018).
//La búsqueda y la creación de reservas también lo ejecutan, así que esto solo mantiene la BD al día entre tanto
public sealed class MantenimientoReservasService(
    IServiceScopeFactory scopes,
    IConfiguration configuracion,
    Hotel.Api.Notificaciones.CambiosNotificaciones cambios,
    ILogger<MantenimientoReservasService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(configuracion.GetConnectionString("HotelDB")))
        {
            log.LogWarning("SQL Server no configurado; mantenimiento de reservas pendiente.");
            return;
        }
        if (!configuracion.GetValue("Mantenimiento:Habilitado", true))
        {
            log.LogInformation("Mantenimiento de reservas deshabilitado por configuración");
            return;
        }

        var intervalo = TimeSpan.FromSeconds(Math.Max(15, configuracion.GetValue("Mantenimiento:SegundosIntervalo", 60)));
        using var temporizador = new PeriodicTimer(intervalo);
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var repo = scope.ServiceProvider.GetRequiredService<IRepositorioReservas>();
                foreach (var (estado, cantidad) in await repo.EjecutarMantenimientoAsync(ct))
                {
                    log.LogInformation("Mantenimiento de reservas: {Cantidad} reservación(es) pasaron a {Estado}", cantidad, estado);
                    if (cantidad > 0) cambios.Avisar();
                }
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                //Un fallo (BD caída, bloqueo) no detiene el servicio: se reintenta en la siguiente vuelta
                log.LogError(ex, "Falló el mantenimiento de reservas");
            }
        } while (await temporizador.WaitForNextTickAsync(ct));
    }
}
