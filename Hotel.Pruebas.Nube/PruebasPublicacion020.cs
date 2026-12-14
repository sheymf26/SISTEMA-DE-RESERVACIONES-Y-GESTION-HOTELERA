using System.Diagnostics;
using System.Reflection;
using System.Text;
using System.Text.Json;
using Hotel.Api.Controllers;
using Hotel.Api.Seguridad;
using Hotel.Api.Servicios;
using Hotel.LogicaNegocio.Configuracion;
using Hotel.LogicaNegocio.Facturacion;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Options;

// Ejecución dirigida: solo datos sintéticos en memoria, sin SQL, SMTP ni servidor HTTP.
internal static class PruebasPublicacion020
{
    public static async Task EjecutarAsync(string[] args)
    {
        var exigirLinux = args.Contains("--exigir-linux");
        if (exigirLinux && (!OperatingSystem.IsLinux() || System.Runtime.InteropServices.RuntimeInformation.ProcessArchitecture != System.Runtime.InteropServices.Architecture.X64))
            throw new InvalidOperationException("Se requiere Linux x64 real.");
        var index = Array.IndexOf(args, "--configuracion");
        if (index < 0 || index + 1 == args.Length) throw new ArgumentException("Falta directorio de configuracion publica.");
        var directory = Path.GetFullPath(args[index + 1]);
        var config = new ConfigurationBuilder().AddJsonFile(Path.Combine(directory, "appsettings.json"))
            .AddJsonFile(Path.Combine(directory, "appsettings.Production.json")).Build();
        var outputIndex = Array.IndexOf(args, "--salida");
        var output = outputIndex < 0 ? null : Path.GetFullPath(args[outputIndex + 1]);
        if (output is not null) Directory.CreateDirectory(output);
        int checks = 0;
        void Check(bool value) { if (!value) throw new InvalidDataException("Comprobacion de publicacion incumplida."); checks++; }

        var assembly = typeof(ComprobantePdf).Assembly;
        using (var logo = assembly.GetManifestResourceStream("Hotel.Api.Recursos.logo-hotel-paraiso.png"))
            Check(logo is { Length: > 0 });
        var generated = new List<object>();
        foreach (var scenario in new[] { "normal", "electronica", "nota-credito" })
        {
            var invoice = Invoice(scenario);
            var bytes = new ComprobantePdf().Generar(invoice, new InformacionHotelDto
            {
                NombreHotel = "Hotel de ensayo sin datos reales", Correo = "ensayo@example.invalid",
                Direccion = "Laboratorio ficticio", Telefono = "NO REAL"
            });
            Check(bytes.Length > 4000 && Encoding.ASCII.GetString(bytes, 0, 5) == "%PDF-" &&
                Encoding.ASCII.GetString(bytes, Math.Max(0, bytes.Length - 128), Math.Min(128, bytes.Length)).Contains("%%EOF"));
            if (output is not null) await File.WriteAllBytesAsync(Path.Combine(output, scenario + ".pdf"), bytes);
            generated.Add(new { Caso = scenario, Bytes = bytes.Length });
        }

        var proxy = DispatchProxy.Create<IRepositorioSeguridad, RepositorioRecuperacionPrueba>();
        var captured = (RepositorioRecuperacionPrueba)(object)proxy;
        var service = new ServicioAutenticacion(proxy, null!, null!, null!, null!);
        async Task Recover(string origin, IConfiguration configuration)
        {
            var controller = new AuthController(service, null!, Options.Create(new OpcionesSesionWeb()), configuration)
            {
                ControllerContext = new ControllerContext { HttpContext = new DefaultHttpContext() }
            };
            var response = await controller.RecuperarPassword(new SolicitudRecuperacion("ensayo@example.invalid", origin), CancellationToken.None);
            Check(response is AcceptedResult);
            var (hash, link) = captured.Ultimo ?? throw new InvalidDataException();
            var uri = new Uri(link);
            Check(uri.Scheme == "https" && uri.Host == "sistema-del-hotel.web.app" &&
                uri.AbsolutePath == "/restablecer-password" && !uri.IsLoopback && string.IsNullOrEmpty(uri.Fragment));
            var query = Microsoft.AspNetCore.WebUtilities.QueryHelpers.ParseQuery(uri.Query);
            Check(query.TryGetValue("token", out var token) && token.Count == 1 &&
                System.Security.Cryptography.CryptographicOperations.FixedTimeEquals(hash, TokenAleatorio.Hash(token[0]!)));
        }
        await Recover(Origenes.App, config);
        await Recover(Origenes.Web, config);
        // Sin enlace APP explícito, el controlador debe conservar el fallback WEB productivo.
        var fallback = new ConfigurationBuilder().AddConfiguration(config)
            .AddInMemoryCollection(new Dictionary<string, string?> { ["Recuperacion:UrlRestablecerApp"] = "" }).Build();
        await Recover(Origenes.App, fallback);
        Check(captured.Llamadas == 3);
        Console.WriteLine(JsonSerializer.Serialize(new
        {
            Correcto = true, Comprobaciones = checks, Linux = OperatingSystem.IsLinux(),
            Arquitectura = System.Runtime.InteropServices.RuntimeInformation.ProcessArchitecture.ToString(),
            Pdf = generated, RecuperacionAppWebFallback = true, SQL = false, SMTP = false,
            MemoriaMaximaBytes = Process.GetCurrentProcess().PeakWorkingSet64
        }));
    }

    static FacturaDto Invoice(string scenario)
    {
        bool electronic = scenario == "electronica", credit = scenario == "nota-credito";
        var lines = Enumerable.Range(1, electronic ? 60 : 2).Select(i => new LineaFacturaDto(
            (short)i, "HOSPEDAJE", null, $"Línea ficticia {i}: habitación, recepción y alimentación — ₡",
            1m, "Unid", 1000m, 1000m, 5m, 50m, "Descuento de ensayo", 950m, 13m, 123.5m, 1073.5m)).ToList();
        var total = lines.Sum(x => x.TotalLinea);
        return new FacturaDto(
            IdFactura: 1, NumeroFactura: "PRUEBA-NO-REAL", TipoDocumento: credit ? "NC" : electronic ? "FE" : "TE",
            Consecutivo: "PRUEBA-SIN-VALIDEZ", Clave: "PRUEBA-NO-TRIBUTARIA", CodigoActividad: "PRUEBA",
            TipoFactura: "ESTADIA", CondicionVenta: "01", MedioPago: "06", Moneda: "CRC",
            IdReserva: 1, CodigoReserva: "RES-PRUEBA", IdCliente: 1,
            ReceptorNombre: "Persona Ficticia", ReceptorTipoId: "PASAPORTE", ReceptorIdentificacion: "PRUEBA-NO-REAL",
            ReceptorCorreo: "persona@example.invalid", FechaEmision: new DateTime(2026, 12, 14),
            Subtotal: lines.Sum(x => x.MontoTotal), Descuento: lines.Sum(x => x.MontoDescuento),
            Impuesto: lines.Sum(x => x.MontoImpuesto), Total: total, Estado: credit ? "ANULADA" : "EMITIDA",
            Referencia: credit ? new ComprobanteReferencia(2, "PRUEBA", "TE", "PRUEBA-ORIGINAL") : null,
            RazonReferencia: credit ? "Anulación ficticia" : null, NotaCredito: null, MotivoAnulacion: null, FechaAnulacion: null,
            EstadoHacienda: "PENDIENTE", MensajeHacienda: null, FechaEnvioHacienda: null, FechaRespuestaHacienda: null,
            TieneXml: electronic, Lineas: lines)
        {
            DatosComprobante = new DatosComprobanteDto(electronic ? "ELECTRONICA_SIMULADA" : "NORMAL", "PRUEBA", null,
                new EmisorComprobante("Hotel Laboratorio", "PRUEBA-NO-REAL", null, "hotel@example.invalid", "Sin datos reales"),
                credit ? [] : [new PagoComprobante("ABONO", "SINPE", total / 2, new DateTime(2026, 12, 14))], null)
        };
    }
}

// Intercepta únicamente la entrega del enlace al repositorio: nunca conecta con una base.
public class RepositorioRecuperacionPrueba : DispatchProxy
{
    public (byte[] Hash, string Link)? Ultimo { get; private set; }
    public int Llamadas { get; private set; }
    protected override object? Invoke(MethodInfo? targetMethod, object?[]? args)
    {
        if (targetMethod?.Name != nameof(IRepositorioSeguridad.SolicitarRecuperacionAsync) || args is null)
            throw new InvalidOperationException("Operacion no permitida en el ensayo.");
        Ultimo = ((byte[])args[1]!, (string)args[2]!);
        Llamadas++;
        return Task.CompletedTask;
    }
}
