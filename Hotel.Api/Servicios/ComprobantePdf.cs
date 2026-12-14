using System.Globalization;
using Hotel.LogicaNegocio.Configuracion;
using Hotel.LogicaNegocio.Correo;
using Hotel.LogicaNegocio.Facturacion;
using QuestPDF.Fluent;
using QuestPDF.Helpers;
using QuestPDF.Infrastructure;

namespace Hotel.Api.Servicios;

//Comprobante en PDF que se adjunta a los correos de facturas (QuestPDF, licencia Community)
//Formato de tiquete de 80 mm, como los que imprime un punto de venta
public sealed class ComprobantePdf : IGeneradorPdfComprobante
{
    private static readonly CultureInfo Cr = CultureInfo.GetCultureInfo("es-CR");
    private const float Ancho = 80;   // mm

    static ComprobantePdf() => QuestPDF.Settings.License = LicenseType.Community;

    //Logo de Hotel Paraíso embebido en el ensamblado (Recursos/logo-hotel-paraiso.png)
    private static readonly Lazy<byte[]?> Logo = new(() =>
    {
        using var flujo = typeof(ComprobantePdf).Assembly.GetManifestResourceStream("Hotel.Api.Recursos.logo-hotel-paraiso.png");
        if (flujo is null) return null;
        using var memoria = new MemoryStream();
        flujo.CopyTo(memoria);
        return memoria.ToArray();
    });

    private static string Monto(decimal monto) => monto.ToString("N2", Cr);

    private static string Titulo(FacturaDto f, bool normal) => f.TipoDocumento switch
    {
        "NC" => normal ? "NOTA DE CRÉDITO" : "NOTA DE CRÉDITO ELECTRÓNICA",
        "FE" => "FACTURA ELECTRÓNICA",
        _ => normal ? "FACTURA" : "TIQUETE ELECTRÓNICO"
    };

    private static string MedioPago(string? codigo) => codigo switch
    {
        "01" or "EFECTIVO" => "01 - Efectivo",
        "02" or "TARJETA" => "02 - Tarjeta",
        "04" or "TRANSFERENCIA" => "04 - Transferencia",
        "06" or "SINPE" => "06 - SINPE Móvil",
        null or "" => "—",
        _ => codigo
    };

    private static string Condicion(string codigo) => codigo switch
    {
        "01" => "Contado",
        "02" => "Crédito",
        _ => codigo
    };

    private static string TipoId(string tipo) => tipo switch
    {
        "01" or "CEDULA" => "Cédula física",
        "02" or "JURIDICA" => "Cédula jurídica",
        "03" or "DIMEX" => "DIMEX",
        "PASAPORTE" => "Pasaporte",
        _ => tipo
    };

    public byte[] Generar(FacturaDto f, InformacionHotelDto? hotel)
    {
        //Los datos del emisor salen de la instantánea del comprobante; si no hay, de la configuración actual
        var emisor = f.DatosComprobante?.Emisor;
        var perfil = f.DatosComprobante?.PerfilFiscal;
        var nombreHotel = emisor?.NombreHotel ?? hotel?.NombreHotel ?? "Hotel";
        var normal = (f.DatosComprobante?.Modalidad ?? "NORMAL") == "NORMAL";
        var gravado = f.Lineas.Where(l => l.MontoImpuesto > 0).Sum(l => l.SubTotal);
        var exento = f.Lineas.Where(l => l.MontoImpuesto <= 0).Sum(l => l.SubTotal);
        var pagos = f.DatosComprobante?.Pagos is { Count: > 0 } p
            ? p.GroupBy(x => x.Metodo).Select(g => (Medio: MedioPago(g.Key), Monto: g.Sum(x => x.Monto))).ToList()
            : [(MedioPago(f.MedioPago), f.Total)];

        return Document.Create(doc => doc.Page(page =>
        {
            page.ContinuousSize(Ancho, Unit.Millimetre);
            page.MarginHorizontal(4, Unit.Millimetre);
            page.MarginVertical(5, Unit.Millimetre);
            page.DefaultTextStyle(t => t.FontSize(7.5f).LineHeight(1.15f));

            page.Content().Column(col =>
            {
                col.Spacing(3);
                void Separador() => col.Item().PaddingVertical(2).LineHorizontal(0.5f)
                    .LineDashPattern([2f, 2f]).LineColor(Colors.Grey.Darken1);
                void Texto(string? texto, bool negrita = false)
                {
                    if (string.IsNullOrWhiteSpace(texto)) return;
                    var t = col.Item().Text(texto); if (negrita) t.Bold();
                }
                void Par(string etiqueta, string valor, bool negrita = false) => col.Item().Row(r =>
                {
                    var e = r.RelativeItem().Text(etiqueta); if (negrita) e.Bold();
                    var v = r.AutoItem().AlignRight().Text(valor); if (negrita) v.Bold();
                });

                // Emisor
                if (Logo.Value is { } logo)
                    col.Item().AlignCenter().Width(38, Unit.Millimetre).Image(logo);
                col.Item().AlignCenter().Text(nombreHotel).FontSize(10).Bold();
                col.Item().AlignCenter().Column(c =>
                {
                    if (!string.IsNullOrWhiteSpace(emisor?.Identificacion)) c.Item().AlignCenter().Text($"Cédula: {emisor.Identificacion}");
                    if ((emisor?.Telefono ?? hotel?.Telefono) is { Length: > 0 } tel) c.Item().AlignCenter().Text($"Tel: {tel}");
                    if ((emisor?.Correo ?? hotel?.Correo) is { Length: > 0 } correo) c.Item().AlignCenter().Text(correo);
                    if ((emisor?.Direccion ?? hotel?.Direccion) is { Length: > 0 } dir) c.Item().AlignCenter().Text(dir);
                });
                Separador();
                col.Item().AlignCenter().Text(Titulo(f, normal)).FontSize(9).Bold();
                if (f.Estado == "ANULADA")
                    col.Item().AlignCenter().Text("*** ANULADO ***").Bold().FontColor(Colors.Red.Darken2);
                Separador();

                // Identificación del comprobante
                if (!normal)
                {
                    Texto("Clave:");
                    col.Item().Text(f.Clave).FontSize(6.5f);
                    Texto($"Consecutivo: {f.Consecutivo}");
                }
                else Texto($"Número: {f.NumeroFactura}");
                Texto($"Fecha: {f.FechaEmision.ToString("dd/MM/yyyy hh:mm tt", Cr)}");
                Texto($"Reservación: {f.CodigoReserva}");
                if (f.Referencia is { } r)
                {
                    Texto($"Anula el comprobante: {r.Consecutivo}");
                    Texto(f.RazonReferencia);
                }
                Separador();

                // Receptor
                Texto("Cliente:", true);
                Texto($"({TipoId(f.ReceptorTipoId)} {f.ReceptorIdentificacion}) {perfil?.NombreRazonSocial ?? f.ReceptorNombre}");
                if (perfil is not null)
                {
                    if (perfil.NombreComercial is { Length: > 0 } comercial) Texto(comercial);
                    Separador();
                    Texto($"Actividad económica: {perfil.CodigoActividad}");
                    Separador();
                    Texto("Dirección:");
                    Texto($"{perfil.ProvinciaNombre}, {perfil.CantonNombre}, {perfil.DistritoNombre}");
                    Texto(perfil.OtrasSenas);
                    Separador();
                    Texto($"Correo: {perfil.Correo}");
                    Texto($"Teléfono: +{perfil.CodigoPaisTelefono} {perfil.Telefono}");
                }
                else Texto($"Correo: {f.ReceptorCorreo}");
                Separador();

                Texto($"Condición: {Condicion(f.CondicionVenta)}");
                Texto($"Plazo: 0 día(s)");
                Separador();
                Texto($"Moneda: {f.Moneda}");
                Texto("Tipo de cambio: 1,00");
                Separador();

                // Líneas
                foreach (var l in f.Lineas)
                {
                    col.Item().Column(c =>
                    {
                        c.Item().Text(l.Descripcion.ToUpper(Cr));
                        c.Item().Text($"{l.Cantidad.ToString("N3", Cr)} x {Monto(l.PrecioUnitario)}");
                        if (l.MontoDescuento > 0)
                            c.Item().Row(x => { x.RelativeItem().Text("Descuento:"); x.AutoItem().Text($"-{Monto(l.MontoDescuento)}"); });
                        if (l.MontoImpuesto > 0)
                            c.Item().Row(x => { x.RelativeItem().Text($"IVA {l.PorcentajeImpuesto.ToString("0.##", Cr)} %:"); x.AutoItem().Text(Monto(l.MontoImpuesto)); });
                        c.Item().Row(x => { x.RelativeItem().Text("Total línea:").Bold(); x.AutoItem().Text(Monto(l.TotalLinea)); });
                    });
                }
                Separador();

                // Totales
                Par("Subtotal:", Monto(f.Subtotal));
                if (f.Descuento > 0) Par("Descuentos:", Monto(f.Descuento));
                Par("Venta neta:", Monto(f.Subtotal - f.Descuento));
                if (gravado > 0) Par("Total gravado:", Monto(gravado));
                if (exento > 0) Par("Total exento:", Monto(exento));
                Par("IVA neto:", Monto(f.Impuesto));
                Par("TOTAL COMPROBANTE:", Monto(f.Total), true);
                Separador();

                //Pagos recibidos hasta la emisión; una nota de crédito no lleva pagos
                if (f.TipoDocumento != "NC")
                {
                    Texto("PAGOS", true);
                    foreach (var (medio, monto) in pagos) Par(medio, Monto(monto));
                    var saldo = f.Total - pagos.Sum(x => x.Monto);
                    if (saldo > 0) Par("Saldo al emitir:", Monto(saldo));
                    Separador();
                }

                col.Item().AlignCenter().Text(normal
                    ? "Gracias por su preferencia"
                    : "Comprobante electrónico simulado: sin validez tributaria").Italic();
                if (!normal && f.EstadoHacienda is { Length: > 0 } estado)
                    col.Item().AlignCenter().Text($"Estado de validación: {estado}").FontSize(6.5f);
            });
        })).GeneratePdf();
    }
}
