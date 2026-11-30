using System.Globalization;
using System.Text;
using System.Xml.Linq;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Facturacion;

//Envío de comprobantes a Hacienda SIMULADO (decisión del curso): se arma el XML con la estructura de la versión 4.4,
//sin firma digital XAdES ni conexión real al Ministerio de Hacienda. El "Hacienda" simulado revisa lo mismo que
//revisaría el real a nivel de datos (clave, consecutivo, montos, receptor) y acepta o rechaza.
//Para pasar a producción solo cambia este servicio: la BD ya guarda XML, respuesta, estado y fechas
public sealed class ServicioHacienda(IRepositorioFacturacion repo)
{
    private static readonly CultureInfo Inv = CultureInfo.InvariantCulture;

    private static readonly Dictionary<string, (string Raiz, string Esquema)> Documentos = new()
    {
        ["FE"] = ("FacturaElectronica", "facturaElectronica"),
        ["TE"] = ("TiqueteElectronico", "tiqueteElectronico"),
        ["NC"] = ("NotaCreditoElectronica", "notaCreditoElectronica")
    };

    private const string BaseEsquemas = "https://cdn.comprobanteselectronicos.go.cr/xml-schemas/v4.4/";

    public Task<List<int>> ListarPorEnviarAsync(int maximo, CancellationToken ct) => repo.ListarPorEnviarAsync(maximo, ct);

    //PENDIENTE -> ENVIADA (con el XML) -> ACEPTADA o RECHAZADA (con el XML de respuesta).
    //Si se cayó entre los dos pasos, la siguiente vuelta retoma desde ENVIADA
    public async Task<ResultadoHacienda> ProcesarAsync(int idFactura, CancellationToken ct)
    {
        var c = await repo.ObtenerParaHaciendaAsync(idFactura, ct)
                ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "El comprobante no existe.");
        if (c.EstadoHacienda is not ("PENDIENTE" or "ENVIADA"))
            throw new ExcepcionNegocio(TipoError.Conflicto,
                $"Hacienda ya respondió por este comprobante: {c.EstadoHacienda}.");

        var emisor = await repo.ObtenerIdentificacionEmisorAsync(ct);
        if (c.EstadoHacienda == "PENDIENTE")
            await repo.RegistrarEstadoHaciendaAsync(idFactura, "ENVIADA", GenerarXml(c, emisor), null,
                "Recibido por Hacienda (simulado): en validación.", c.MedioPago, ct);

        var (aceptado, mensaje) = Evaluar(c);
        await repo.RegistrarEstadoHaciendaAsync(idFactura, aceptado ? "ACEPTADA" : "RECHAZADA", null,
            GenerarRespuesta(c, emisor, aceptado, mensaje), Recortar(mensaje, 500), null, ct);
        return new ResultadoHacienda(idFactura, c.Consecutivo, aceptado ? "ACEPTADA" : "RECHAZADA", mensaje);
    }

    //Validaciones de datos que también hace Hacienda (las de firma y esquema XSD no aplican en la simulación)
    private static (bool Aceptado, string Mensaje) Evaluar(ComprobanteHacienda c)
    {
        var errores = new List<string>();
        if (c.Clave.Length != 50 || !c.Clave.All(char.IsAsciiDigit) || !c.Clave.StartsWith("506"))
            errores.Add("La clave debe tener 50 dígitos y empezar con 506.");
        if (c.Consecutivo.Length != 20 || !c.Consecutivo.All(char.IsAsciiDigit))
            errores.Add("El consecutivo debe tener 20 dígitos.");
        else if (c.Clave.Length == 50 && c.Clave.Substring(21, 20) != c.Consecutivo)
            errores.Add("El consecutivo no coincide con el que va dentro de la clave.");
        if (c.Lineas.Count == 0)
            errores.Add("El comprobante no tiene líneas de detalle.");
        if (c.Total != c.Subtotal - c.Descuento + c.Impuesto || c.Lineas.Sum(l => l.TotalLinea) != c.Total)
            errores.Add("Los totales del resumen no coinciden con el detalle.");
        if (c.TipoDocumento == "FE" && c.ReceptorTipoId is not ("CEDULA" or "DIMEX"))
            errores.Add("Una factura electrónica necesita un receptor con cédula o DIMEX.");
        if (c.TipoDocumento == "NC" && c.ClaveReferencia is null)
            errores.Add("La nota de crédito no indica el comprobante que anula.");

        if (errores.Count > 0) return (false, "Rechazado (simulado): " + string.Join(" ", errores));

        var sinCabys = c.Lineas.Count(l => string.IsNullOrWhiteSpace(l.CodigoCabys));
        return (true, "Aceptado (simulado)." + (sinCabys > 0
            ? $" Aviso: {sinCabys} línea(s) sin código CABYS; el Hacienda real las rechazaría."
            : ""));
    }

    private static byte[] GenerarXml(ComprobanteHacienda c, string emisor)
    {
        var (raiz, esquema) = Documentos[c.TipoDocumento];
        XNamespace ns = BaseEsquemas + esquema;

        var receptor = c.TipoDocumento == "TE" && c.ReceptorTipoId == "PASAPORTE"
            ? new XElement(ns + "Receptor",
                new XElement(ns + "Nombre", c.ReceptorNombre),
                new XElement(ns + "IdentificacionExtranjero", c.ReceptorIdentificacion),
                new XElement(ns + "CorreoElectronico", c.ReceptorCorreo))
            : new XElement(ns + "Receptor",
                new XElement(ns + "Nombre", c.ReceptorNombre),
                new XElement(ns + "Identificacion",
                    new XElement(ns + "Tipo", TipoIdentificacion(c.ReceptorTipoId)),
                    new XElement(ns + "Numero", c.ReceptorIdentificacion)),
                new XElement(ns + "CorreoElectronico", c.ReceptorCorreo));

        var lineas = c.Lineas.Select(l => new XElement(ns + "LineaDetalle",
            new XElement(ns + "NumeroLinea", l.NumeroLinea),
            string.IsNullOrWhiteSpace(l.CodigoCabys) ? null : new XElement(ns + "CodigoCABYS", l.CodigoCabys),
            new XElement(ns + "Cantidad", Monto(l.Cantidad)),
            new XElement(ns + "UnidadMedida", l.UnidadMedida),
            new XElement(ns + "Detalle", l.Descripcion),
            new XElement(ns + "PrecioUnitario", Monto(l.PrecioUnitario)),
            new XElement(ns + "MontoTotal", Monto(l.MontoTotal)),
            l.MontoDescuento > 0
                ? new XElement(ns + "Descuento",
                    new XElement(ns + "MontoDescuento", Monto(l.MontoDescuento)),
                    new XElement(ns + "NaturalezaDescuento", l.NaturalezaDescuento))
                : null,
            new XElement(ns + "SubTotal", Monto(l.SubTotal)),
            l.PorcentajeImpuesto > 0
                ? new XElement(ns + "Impuesto",
                    new XElement(ns + "Codigo", "01"),               // IVA
                    new XElement(ns + "CodigoTarifaIVA", "08"),      // tarifa general 13 %
                    new XElement(ns + "Tarifa", Monto(l.PorcentajeImpuesto)),
                    new XElement(ns + "Monto", Monto(l.MontoImpuesto)))
                : null,
            new XElement(ns + "MontoTotalLinea", Monto(l.TotalLinea))));

        var gravado = c.Lineas.Where(l => l.PorcentajeImpuesto > 0).Sum(l => l.MontoTotal);
        var exento = c.Lineas.Where(l => l.PorcentajeImpuesto == 0).Sum(l => l.MontoTotal);

        var documento = new XDocument(new XDeclaration("1.0", "utf-8", null),
            new XComment(" Comprobante SIMULADO para el curso: sin firma digital XAdES y sin envío real a Hacienda "),
            new XElement(ns + raiz,
                new XElement(ns + "Clave", c.Clave),
                new XElement(ns + "CodigoActividadEmisor", c.CodigoActividad),
                new XElement(ns + "NumeroConsecutivo", c.Consecutivo),
                new XElement(ns + "FechaEmision", Fecha(c.FechaEmision)),
                new XElement(ns + "Emisor",
                    new XElement(ns + "Nombre", "Hotel (emisor de ejemplo)"),
                    new XElement(ns + "Identificacion",
                        new XElement(ns + "Tipo", "02"),             // cédula jurídica
                        new XElement(ns + "Numero", emisor))),
                receptor,
                new XElement(ns + "CondicionVenta", c.CondicionVenta),
                c.MedioPago is null ? null : new XElement(ns + "MedioPago", new XElement(ns + "TipoMedioPago", c.MedioPago)),
                new XElement(ns + "DetalleServicio", lineas),
                new XElement(ns + "ResumenFactura",
                    new XElement(ns + "CodigoTipoMoneda",
                        new XElement(ns + "CodigoMoneda", c.Moneda),
                        new XElement(ns + "TipoCambio", Monto(c.TipoCambio))),
                    new XElement(ns + "TotalServGravados", Monto(gravado)),
                    new XElement(ns + "TotalServExentos", Monto(exento)),
                    new XElement(ns + "TotalGravado", Monto(gravado)),
                    new XElement(ns + "TotalExento", Monto(exento)),
                    new XElement(ns + "TotalVenta", Monto(c.Subtotal)),
                    new XElement(ns + "TotalDescuentos", Monto(c.Descuento)),
                    new XElement(ns + "TotalVentaNeta", Monto(c.Subtotal - c.Descuento)),
                    new XElement(ns + "TotalImpuesto", Monto(c.Impuesto)),
                    new XElement(ns + "TotalComprobante", Monto(c.Total))),
                c.ClaveReferencia is null
                    ? null
                    : new XElement(ns + "InformacionReferencia",
                        new XElement(ns + "TipoDocIR", c.TipoDocumentoReferencia == "TE" ? "04" : "01"),
                        new XElement(ns + "Numero", c.ClaveReferencia),
                        new XElement(ns + "FechaEmisionIR", Fecha(c.FechaReferencia!.Value)),
                        new XElement(ns + "Codigo", "01"),           // anula documento de referencia
                        new XElement(ns + "Razon", c.RazonReferencia))));
        return Bytes(documento);
    }

    private static byte[] GenerarRespuesta(ComprobanteHacienda c, string emisor, bool aceptado, string mensaje)
    {
        XNamespace ns = BaseEsquemas + "mensajeHacienda";
        var documento = new XDocument(new XDeclaration("1.0", "utf-8", null),
            new XComment(" Respuesta SIMULADA de Hacienda "),
            new XElement(ns + "MensajeHacienda",
                new XElement(ns + "Clave", c.Clave),
                new XElement(ns + "TipoIdentificacionEmisor", "02"),
                new XElement(ns + "NumeroCedulaEmisor", emisor),
                new XElement(ns + "NombreReceptor", c.ReceptorNombre),
                new XElement(ns + "Mensaje", aceptado ? "1" : "3"),   // 1 aceptado, 3 rechazado
                new XElement(ns + "DetalleMensaje", mensaje),
                new XElement(ns + "MontoTotalImpuesto", Monto(c.Impuesto)),
                new XElement(ns + "TotalFactura", Monto(c.Total))));
        return Bytes(documento);
    }

    private static string TipoIdentificacion(string tipo) => tipo switch
    {
        "CEDULA" => "01",   // física
        "DIMEX" => "03",
        _ => "05"           // extranjero no domiciliado
    };

    //Hacienda pide la hora con el desfase de Costa Rica
    private static string Fecha(DateTime f) => f.ToString("yyyy-MM-dd'T'HH:mm:ss", Inv) + "-06:00";

    private static string Monto(decimal valor) => valor.ToString("0.00000", Inv);

    private static byte[] Bytes(XDocument documento)
    {
        using var flujo = new MemoryStream();
        using (var escritor = new StreamWriter(flujo, new UTF8Encoding(false)))
            documento.Save(escritor, SaveOptions.None);
        return flujo.ToArray();
    }

    private static string Recortar(string texto, int maximo) => texto.Length <= maximo ? texto : texto[..maximo];
}
