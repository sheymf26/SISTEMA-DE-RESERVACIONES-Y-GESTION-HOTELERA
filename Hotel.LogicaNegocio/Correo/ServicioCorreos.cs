using Hotel.LogicaNegocio.Configuracion;
using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.LogicaNegocio.Correo;

//La BD encola los correos (reservas, cancelaciones, abonos vencidos, facturas, recuperación de contraseña) en dbo.ColaCorreo;
//este servicio los envía y marca ENVIADO o, tras MAX_INTENTOS_CORREO fallos, ERROR

public sealed record CorreoPendiente(long IdCorreo, string Destinatario, string Asunto, string Cuerpo, string Tipo, byte Intentos,
    int? IdReferencia = null);

public sealed record AdjuntoCorreo(string Nombre, byte[] Contenido, string TipoMime);

public interface IRepositorioCorreos
{
    Task<List<CorreoPendiente>> ListarPendientesAsync(int maximo, CancellationToken ct);
    Task<int> ObtenerMaxIntentosAsync(CancellationToken ct);
    Task MarcarEnviadoAsync(long idCorreo, string? cuerpoReemplazo, CancellationToken ct);
    Task MarcarErrorAsync(long idCorreo, string error, int maxIntentos, CancellationToken ct);
    //XML del comprobante y de la respuesta de Hacienda (simulada), si ya existen
    Task<List<AdjuntoCorreo>> AdjuntosFacturaAsync(int idFactura, CancellationToken ct);
}

//Implementado en la API (SMTP o carpeta local en desarrollo)
public interface IEnviadorCorreo
{
    //nombreRemitente null = el configurado en la sección Correo
    Task EnviarAsync(string destinatario, string asunto, string cuerpo, IReadOnlyList<AdjuntoCorreo> adjuntos,
                     string? nombreRemitente, CancellationToken ct);
}

//Implementado en la API (QuestPDF)
public interface IGeneradorPdfComprobante
{
    byte[] Generar(FacturaDto factura, InformacionHotelDto? hotel);
}

public sealed record ResultadoEnvioCorreos(int Enviados, int Fallidos);

public sealed class ServicioCorreos(IRepositorioCorreos repo, IEnviadorCorreo enviador, IRepositorioConfiguracion configuracion,
                                    IRepositorioFacturacion facturas, IGeneradorPdfComprobante pdf)
{
    //Tipos cuyo cuerpo lleva un dato secreto (el enlace con el token): después de enviarlo no se deja en la BD
    private static readonly HashSet<string> TiposSensibles = ["RECUPERAR_PASSWORD"];
    private const string CuerpoEliminado = "(Contenido eliminado después del envío: contenía un enlace de un solo uso.)";
    //La respuesta de Hacienda lleva los XML; IdReferencia = IdFactura
    private static readonly HashSet<string> TiposConXml = ["FACTURA_HACIENDA"];
    //Los correos de comprobantes llevan el PDF; IdReferencia = IdFactura
    private static readonly HashSet<string> TiposConPdf = ["FACTURA_EMITIDA", "FACTURA_HACIENDA"];

    public async Task<ResultadoEnvioCorreos> ProcesarPendientesAsync(int maximo, CancellationToken ct)
    {
        var pendientes = await repo.ListarPendientesAsync(maximo, ct);
        if (pendientes.Count == 0) return new ResultadoEnvioCorreos(0, 0);

        var maxIntentos = await repo.ObtenerMaxIntentosAsync(ct);
        //Remitente con el nombre real del hotel si ya está configurado
        var hotel = await configuracion.ObtenerHotelAsync(ct);
        var nombreHotel = hotel?.NombreHotel;
        int enviados = 0, fallidos = 0;
        foreach (var correo in pendientes)
        {
            try
            {
                var adjuntos = new List<AdjuntoCorreo>();
                if (correo.IdReferencia is int idFactura)
                {
                    if (TiposConPdf.Contains(correo.Tipo) && await facturas.ObtenerAsync(idFactura, ct) is { } factura)
                    {
                        //Modalidad y emisor salen de la instantánea del comprobante
                        factura = factura with { DatosComprobante = factura.DatosComprobante ?? await facturas.ObtenerDatosComprobanteAsync(idFactura, ct) };
                        adjuntos.Add(new AdjuntoCorreo($"{factura.NumeroFactura}.pdf", pdf.Generar(factura, hotel), "application/pdf"));
                    }
                    if (TiposConXml.Contains(correo.Tipo))
                        adjuntos.AddRange(await repo.AdjuntosFacturaAsync(idFactura, ct));
                }
                await enviador.EnviarAsync(correo.Destinatario, correo.Asunto, correo.Cuerpo, adjuntos, nombreHotel, ct);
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
