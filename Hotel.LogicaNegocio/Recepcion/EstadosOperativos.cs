using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Recepcion;

// Lectura calculada por SQL con su reloj UTC; no son nuevos valores de res.Reserva.Estado.
public sealed class EstadoOperativoReserva
{
    public int IdReserva { get; init; }
    public string EstadoReserva { get; init; } = "";
    public string Situacion { get; init; } = "";
    public string EstadoPago { get; init; } = "";
    public decimal SaldoPorCobrar { get; init; }
    public decimal SaldoAFavor { get; init; }
    public DateTime EntradaPrevistaUtc { get; init; }
    public DateTime SalidaPrevistaUtc { get; init; }
    public DateTime? CheckInRealUtc { get; init; }
    public DateTime? CheckOutRealUtc { get; init; }
    public DateTime? NoShowRealUtc { get; init; }
    public bool HistorialLegado { get; init; }
    public bool PuedeCheckIn { get; init; }
    public bool PuedeNoShow { get; init; }
    public decimal? PorcentajeNoShow { get; init; }
    public decimal? RetencionNoShow { get; init; }
    public DateTime ConsultaUtc { get; init; }
}
public sealed record SolicitudNoShow([Required, StringLength(500, MinimumLength = 10)] string Motivo,
    [Required, Range(typeof(decimal), "0", "9999999999.99", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true)] decimal? MontoPagadoEsperado,
    [Required, Range(0, 100)] decimal? PorcentajeEsperado);
