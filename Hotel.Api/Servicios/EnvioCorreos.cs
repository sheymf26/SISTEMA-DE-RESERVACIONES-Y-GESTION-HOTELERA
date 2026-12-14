using System.Net;
using System.Net.Mail;
using System.Text;
using Hotel.LogicaNegocio.Correo;
using Microsoft.Extensions.Options;

namespace Hotel.Api.Servicios;

//Sección "Correo" de la configuración. Usuario y Clave del SMTP van en user secrets o variables de entorno, nunca en Git
public sealed class OpcionesCorreo
{
    public const string Seccion = "Correo";

    public bool Habilitado { get; init; } = true;
    public string Modo { get; init; } = "Carpeta";                  // Carpeta (desarrollo: archivos .eml) o Smtp
    public string Carpeta { get; init; } = "App_Data/correos";
    public string Remitente { get; init; } = "no-responder@hotel.test";
    public string NombreRemitente { get; init; } = "Hotel Paraíso";
    public int SegundosIntervalo { get; init; } = 30;
    public string? SmtpHost { get; init; }
    public int SmtpPuerto { get; init; } = 587;
    public bool SmtpSsl { get; init; } = true;
    public string? SmtpUsuario { get; init; }
    public string? SmtpClave { get; init; }
}

//En modo Carpeta cada correo queda como un archivo .eml que se abre con cualquier cliente de correo
public sealed class EnviadorCorreoSmtp(IOptions<OpcionesCorreo> opciones, IHostEnvironment entorno) : IEnviadorCorreo
{
    private readonly OpcionesCorreo _o = opciones.Value;

    public async Task EnviarAsync(string destinatario, string asunto, string cuerpo, IReadOnlyList<AdjuntoCorreo> adjuntos,
                                  string? nombreRemitente, CancellationToken ct)
    {
        var nombre = string.IsNullOrWhiteSpace(nombreRemitente) ? _o.NombreRemitente : nombreRemitente.Trim();
        using var mensaje = new MailMessage(new MailAddress(_o.Remitente, nombre, Encoding.UTF8), new MailAddress(destinatario))
        {
            Subject = asunto,
            Body = cuerpo,
            IsBodyHtml = false,
            SubjectEncoding = Encoding.UTF8,
            BodyEncoding = Encoding.UTF8,
            BodyTransferEncoding = System.Net.Mime.TransferEncoding.QuotedPrintable   // legible al abrir el .eml
        };
        foreach (var a in adjuntos)
            mensaje.Attachments.Add(new Attachment(new MemoryStream(a.Contenido), a.Nombre, a.TipoMime));
        using var cliente = CrearCliente();
        await cliente.SendMailAsync(mensaje, ct);
    }

    private SmtpClient CrearCliente()
    {
        if (string.Equals(_o.Modo, "Carpeta", StringComparison.OrdinalIgnoreCase))
        {
            var carpeta = Path.GetFullPath(Path.Combine(entorno.ContentRootPath, _o.Carpeta));
            Directory.CreateDirectory(carpeta);
            return new SmtpClient { DeliveryMethod = SmtpDeliveryMethod.SpecifiedPickupDirectory, PickupDirectoryLocation = carpeta };
        }

        if (string.IsNullOrWhiteSpace(_o.SmtpHost))
            throw new InvalidOperationException("Falta Correo:SmtpHost para enviar por SMTP.");
        var smtp = new SmtpClient(_o.SmtpHost, _o.SmtpPuerto) { EnableSsl = _o.SmtpSsl, DeliveryMethod = SmtpDeliveryMethod.Network };
        if (!string.IsNullOrWhiteSpace(_o.SmtpUsuario))
            smtp.Credentials = new NetworkCredential(_o.SmtpUsuario, _o.SmtpClave);
        return smtp;
    }
}

//Revisa la cola cada SegundosIntervalo (por defecto 30 s) y envía hasta 50 correos por vuelta
public sealed class EnvioCorreosService(
    IServiceScopeFactory scopes,
    IOptions<OpcionesCorreo> opciones,
    ILogger<EnvioCorreosService> log) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken ct)
    {
        var o = opciones.Value;
        if (!o.Habilitado)
        {
            log.LogInformation("Envío de correos deshabilitado por configuración");
            return;
        }
        log.LogInformation("Envío de correos en modo {Modo}", o.Modo);

        using var temporizador = new PeriodicTimer(TimeSpan.FromSeconds(Math.Max(5, o.SegundosIntervalo)));
        do
        {
            try
            {
                await using var scope = scopes.CreateAsyncScope();
                var correos = scope.ServiceProvider.GetRequiredService<ServicioCorreos>();
                var r = await correos.ProcesarPendientesAsync(50, ct);
                if (r.Enviados > 0 || r.Fallidos > 0)
                    log.LogInformation("Correos: {Enviados} enviado(s), {Fallidos} con error", r.Enviados, r.Fallidos);
            }
            catch (OperationCanceledException) when (ct.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                log.LogError(ex, "Falló la revisión de la cola de correos");
            }
        } while (await temporizador.WaitForNextTickAsync(ct));
    }
}
