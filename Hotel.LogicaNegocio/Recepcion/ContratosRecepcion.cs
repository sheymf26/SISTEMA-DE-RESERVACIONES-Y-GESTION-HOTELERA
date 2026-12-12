using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Recepcion;

//Solo formato de entrada: fechas válidas, estado de la habitación, tarjetas por huésped, etc. los valida la BD

//Entrada

public sealed class FiltroPanelRecepcion
{
    public DateOnly? Fecha { get; init; }          // por defecto hoy
}

//Lo envía la cerradura o el lector de QR de la puerta
public sealed record SolicitudAcceso(
    [Required(ErrorMessage = "Indique el token leído del QR."), StringLength(100)] string Token,
    [Range(1, int.MaxValue, ErrorMessage = "Indique la habitación.")] int IdHabitacion,
    [RegularExpression("^(QR|TARJETA)$", ErrorMessage = "El medio debe ser QR o TARJETA.")] string Medio = "QR");

//Salida

public sealed record HabitacionEstadia(int IdReservaHabitacion, int IdHabitacion, string Codigo, string EstadoHabitacion,
                                       byte Adultos, byte Ninos);

public sealed record EstadiaResumen(
    int IdReserva, string CodigoReserva, string Estado, int IdCliente, string Cliente, string? Telefono,
    DateOnly FechaEntrada, DateOnly FechaSalida, List<HabitacionEstadia> Habitaciones,
    decimal Total, decimal MontoPagado, decimal SaldoTotal)
{
    public EstadoOperativoReserva? Operacion { get; init; }
}

//Llegadas: entran ese día (las PENDIENTE todavía deben el anticipo). Salidas: hospedados que salen ese día o ya debieron salir
public sealed record PanelRecepcion(DateOnly Fecha, List<EstadiaResumen> Llegadas, List<EstadiaResumen> Salidas,
                                    List<EstadiaResumen> Hospedados)
{
    public DateTime ConsultaUtc { get; init; }
}

//Última fila de hab.sp_CheckOut: la factura de la estadía y cuánto falta cobrar o devolver
public sealed class ResultadoCheckOut
{
    public int IdFactura { get; init; }
    public string TipoDocumento { get; init; } = "";
    public string Consecutivo { get; init; } = "";
    public string Clave { get; init; } = "";
    public decimal Subtotal { get; init; }
    public decimal Descuento { get; init; }
    public decimal Impuesto { get; init; }
    public decimal Total { get; init; }
    public string Estado { get; init; } = "";
    public decimal MontoPagado { get; init; }
    public decimal SaldoPorCobrar { get; init; }
    public decimal SaldoAFavorCliente { get; init; }
}

public sealed record TarjetaDto(
    int IdTarjeta, int IdReservaHabitacion, string Habitacion, string CodigoTarjeta, string Estado,
    DateTime ValidaDesde, DateTime ValidaHasta, DateTime FechaEmision, DateTime? FechaRevocacion);

//TokenQR solo se entrega UNA vez (la BD guarda su hash): se imprime o se envía al huésped como QR
public sealed record TarjetaEmitida(int IdTarjeta, string CodigoTarjeta, string TokenQR, DateTime ValidaHasta);

public sealed class ResultadoAcceso
{
    public bool Permitido { get; init; }
    public string Mensaje { get; init; } = "";
}
