namespace Hotel.LogicaNegocio.Correo;

//La BD encola los correos (reservas, cancelaciones, abonos vencidos, facturas, recuperación de contraseña) en dbo.ColaCorreo;
//este servicio los envía y marca ENVIADO o, tras MAX_INTENTOS_CORREO fallos, ERROR

public sealed record CorreoPendiente(long IdCorreo, string Destinatario, string Asunto, string Cuerpo, string Tipo, byte Intentos);

public interface IRepositorioCorreos
{
    Task<List<CorreoPendiente>> ListarPendientesAsync(int maximo, CancellationToken ct);
    Task<int> ObtenerMaxIntentosAsync(CancellationToken ct);
    Task MarcarEnviadoAsync(long idCorreo, string? cuerpoReemplazo, CancellationToken ct);
    Task MarcarErrorAsync(long idCorreo, string error, int maxIntentos, CancellationToken ct);
}

//Implementado en la API (SMTP o carpeta local en desarrollo)
public interface IEnviadorCorreo
{
    Task EnviarAsync(string destinatario, string asunto, string cuerpo, CancellationToken ct);
}

public sealed record ResultadoEnvioCorreos(int Enviados, int Fallidos);

public sealed class ServicioCorreos(IRepositorioCorreos repo, IEnviadorCorreo enviador)
{
    //Tipos cuyo cuerpo lleva un dato secreto (el enlace con el token): después de enviarlo no se deja en la BD
    private static readonly HashSet<string> TiposSensibles = ["RECUPERAR_PASSWORD"];
    private const string CuerpoEliminado = "(Contenido eliminado después del envío: contenía un enlace de un solo uso.)";

    public async Task<ResultadoEnvioCorreos> ProcesarPendientesAsync(int maximo, CancellationToken ct)
    {
        var pendientes = await repo.ListarPendientesAsync(maximo, ct);
        if (pendientes.Count == 0) return new ResultadoEnvioCorreos(0, 0);

        var maxIntentos = await repo.ObtenerMaxIntentosAsync(ct);
        int enviados = 0, fallidos = 0;
        foreach (var correo in pendientes)
        {
            try
            {
                await enviador.EnviarAsync(correo.Destinatario, correo.Asunto, correo.Cuerpo, ct);
                await repo.MarcarEnviadoAsync(correo.IdCorreo, TiposSensibles.Contains(correo.Tipo) ? CuerpoEliminado : null, ct);
                enviados++;
            }
            catch (Exception ex) when (ex is not OperationCanceledException)
            {
                await repo.MarcarErrorAsync(correo.IdCorreo, ex.Message, maxIntentos, ct);
                fallidos++;
            }
        }
        return new ResultadoEnvioCorreos(enviados, fallidos);
    }
}
