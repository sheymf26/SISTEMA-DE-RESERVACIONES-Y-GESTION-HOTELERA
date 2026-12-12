using Hotel.LogicaNegocio.Notificaciones;
using Microsoft.Data.SqlClient;

namespace Hotel.Api.Servicios;

// Una tarea compartida; sin un temporizador SQL por usuario. Solo crea avisos, nunca cambia operaciones.
public sealed class ProgramacionNotificacionesService(IServiceScopeFactory scopes, IConfiguration config, Hotel.Api.Notificaciones.CambiosNotificaciones cambios,
    ILogger<ProgramacionNotificacionesService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(config.GetConnectionString("HotelDB")) || !config.GetValue("Notificaciones:Habilitado", true)) return;
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(30));
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                await scope.ServiceProvider.GetRequiredService<IRepositorioNotificaciones>().ProgramarAsync(ct);
                cambios.Avisar();
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested) { return; }
            catch (Exception e)
            {
                // No se escriben cuerpos, parámetros, configuración ni mensajes SQL con datos personales.
                log.LogWarning("Programación de avisos pendiente. Tipo={Tipo}; CodigoSql={Codigo}", e.GetType().Name, (e as SqlException)?.Number);
            }
        } while (await timer.WaitForNextTickAsync(ct));
    }
}
