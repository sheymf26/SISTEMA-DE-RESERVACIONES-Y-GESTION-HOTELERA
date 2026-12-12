using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Facturacion;

//Los comprobantes los arma la BD (fac.sp_GenerarFacturaEstadia, fac.sp_AnularFactura): aquí solo hay formato de entrada y lectura

//Entrada

public sealed class FiltroFacturas
{
    public string? TipoDocumento { get; init; }    // FE, TE o NC
    public string? Estado { get; init; }           // EMITIDA, PAGADA o ANULADA
    public string? EstadoHacienda { get; init; }   // PENDIENTE, ENVIADA, ACEPTADA o RECHAZADA
    public DateOnly? Desde { get; init; }          // fecha de emisión
    public DateOnly? Hasta { get; init; }
    public int? IdReserva { get; init; }
    public int? IdCliente { get; init; }
    public string? Texto { get; init; }            // consecutivo, clave, número FAC-, código RES- o receptor
    [Range(1, int.MaxValue)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 20;
}

//Solo después de anular el comprobante anterior (o si el check-out no lo emitió)
public sealed record SolicitudFacturaEstadia([Range(1, int.MaxValue, ErrorMessage = "Indique la reservación.")] int IdReserva);

public sealed record SolicitudAnulacionFactura(
    [Required(ErrorMessage = "Indique el motivo de la anulación."), StringLength(180)] string Motivo);

//Salida

public sealed record ComprobanteReferencia(int IdFactura, string NumeroFactura, string TipoDocumento, string Consecutivo);

public sealed record LineaFacturaDto(
    short NumeroLinea, string TipoLinea, string? CodigoCabys, string Descripcion, decimal Cantidad, string UnidadMedida,
    decimal PrecioUnitario, decimal MontoTotal, decimal PorcentajeDescuento, decimal MontoDescuento, string? NaturalezaDescuento,
    decimal SubTotal, decimal PorcentajeImpuesto, decimal MontoImpuesto, decimal TotalLinea);

public sealed record FacturaResumen(
    int IdFactura, string NumeroFactura, string TipoDocumento, string Consecutivo, string Clave, string TipoFactura,
    int IdReserva, string CodigoReserva, int IdCliente, string ReceptorNombre, string ReceptorIdentificacion,
    DateTime FechaEmision, decimal Total, string Estado, string EstadoHacienda)
{
    public string Modalidad { get; init; } = "ELECTRONICA_SIMULADA";
    public string IdentificadorPublico { get; init; } = "";
}

public sealed record PaginaFacturas(int Total, int Pagina, int Tamano, List<FacturaResumen> Items);

//Referencia = comprobante que anula esta nota de crédito; NotaCredito = la que anuló este comprobante
public sealed record FacturaDto(
    int IdFactura, string NumeroFactura, string TipoDocumento, string Consecutivo, string Clave, string CodigoActividad,
    string TipoFactura, string CondicionVenta, string? MedioPago, string Moneda,
    int IdReserva, string CodigoReserva, int IdCliente,
    string ReceptorNombre, string ReceptorTipoId, string ReceptorIdentificacion, string ReceptorCorreo,
    DateTime FechaEmision, decimal Subtotal, decimal Descuento, decimal Impuesto, decimal Total, string Estado,
    ComprobanteReferencia? Referencia, string? RazonReferencia, ComprobanteReferencia? NotaCredito,
    string? MotivoAnulacion, DateTime? FechaAnulacion,
    string EstadoHacienda, string? MensajeHacienda, DateTime? FechaEnvioHacienda, DateTime? FechaRespuestaHacienda,
    bool TieneXml, List<LineaFacturaDto> Lineas)
{
    public DatosComprobanteDto? DatosComprobante { get; init; }
}

public sealed class NotaCreditoEmitida
{
    public int IdNotaCredito { get; init; }
    public string Consecutivo { get; init; } = "";
    public string Clave { get; init; } = "";
    public decimal Total { get; init; }
}

public sealed record ArchivoXml(string Nombre, byte[] Contenido);

//Todo lo que necesita el XML de un comprobante (incluye la clave del comprobante que anula, si es nota de crédito)
public sealed record ComprobanteHacienda(
    int IdFactura, string TipoDocumento, string Clave, string Consecutivo, string CodigoActividad, DateTime FechaEmision,
    string CondicionVenta, string? MedioPago, string Moneda, decimal TipoCambio,
    string ReceptorNombre, string ReceptorTipoId, string ReceptorIdentificacion, string ReceptorCorreo,
    decimal Subtotal, decimal Descuento, decimal Impuesto, decimal Total, string EstadoHacienda,
    string? ClaveReferencia, string? TipoDocumentoReferencia, DateTime? FechaReferencia, string? RazonReferencia,
    List<LineaFacturaDto> Lineas)
{
    public DatosComprobanteDto? DatosComprobante { get; init; }
}

//Resultado de procesar un comprobante ante Hacienda (simulado)
public sealed record ResultadoHacienda(int IdFactura, string Consecutivo, string EstadoHacienda, string Mensaje);
