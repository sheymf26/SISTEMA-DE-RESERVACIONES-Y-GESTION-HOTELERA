using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Validaciones;
using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.LogicaNegocio.Reservas;

//Solo formato de entrada: disponibilidad, precios, descuentos, abonos y penalizaciones los calcula la BD

//Entrada

public sealed class FiltroDisponibilidad
{
    [Required(ErrorMessage = "Indique la fecha de entrada.")] public DateOnly? FechaEntrada { get; init; }
    [Required(ErrorMessage = "Indique la fecha de salida.")] [FechaPosterior(nameof(FechaEntrada))] public DateOnly? FechaSalida { get; init; }
    [Range(1, 8, ErrorMessage = "La cantidad de personas debe estar entre 1 y 8.")] public byte Personas { get; init; } = 1;
    public int? IdTipoHabitacion { get; init; }
}

//IdHabitacion = habitación elegida; si es null la BD asigna la más adecuada del tipo (o cualquiera con capacidad)
public sealed record HabitacionSolicitada(
    int? IdHabitacion,
    int? IdTipoHabitacion,
    [Range(1, 8, ErrorMessage = "Cada habitación necesita al menos un adulto.")] byte Adultos,
    [Range(0, 7)] byte Ninos = 0);

//IdCliente solo lo usa recepción; en la app el cliente es el usuario de la sesión
public sealed record SolicitudReserva(
    DateOnly FechaEntrada,
    [FechaPosterior(nameof(FechaEntrada))] DateOnly FechaSalida,
    [Required, MinLength(1, ErrorMessage = "Indique al menos una habitación."), MaxLength(10)] List<HabitacionSolicitada> Habitaciones,
    int? IdCliente = null,
    [StringLength(30)] string? CodigoDescuento = null,
    [StringLength(500)] string? Observaciones = null,
    int? VersionPoliticaAceptada = null,
    bool AceptaPolitica = false,
    SolicitudPreferenciaFactura? Facturacion = null);

public sealed class FiltroReservas
{
    public string? Estado { get; init; }
    public DateOnly? Desde { get; init; }          // estadías que tocan el rango [Desde, Hasta]
    public DateOnly? Hasta { get; init; }
    public int? IdCliente { get; init; }
    public string? Texto { get; init; }            // código RES-..., nombre o identificación del cliente
    [Range(1, int.MaxValue)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 20;
}

//Recepción puede aplicar cualquier descuento vigente (por id o código); la app solo códigos promocionales
public sealed record SolicitudDescuento(int? IdDescuento, [StringLength(30)] string? Codigo);

public sealed record SolicitudPago(
    [Required, RegularExpression("^(ANTICIPO|ABONO|PAGO_FINAL|REEMBOLSO)$",
        ErrorMessage = "Tipo de movimiento inválido: ANTICIPO, ABONO, PAGO_FINAL o REEMBOLSO.")] string TipoMovimiento,
    [Required, RegularExpression("^(EFECTIVO|TARJETA|TRANSFERENCIA|SINPE)$",
        ErrorMessage = "Método inválido: EFECTIVO, TARJETA, TRANSFERENCIA o SINPE.")] string Metodo,
    [MontoPositivo] decimal Monto,
    [StringLength(50)] string? Referencia = null);

//Pago registrado por error (monto, método o reservación equivocados): se anula y se registra el correcto
public sealed record SolicitudAnulacionPago(
    [Required(ErrorMessage = "Indique el motivo de la anulación."), StringLength(200)] string Motivo);

public sealed record SolicitudOcupacion(
    [Range(1, 8, ErrorMessage = "Debe haber al menos un adulto.")] byte Adultos,
    [Range(0, 7)] byte Ninos);

//Sin IdHabitacionNueva la BD asigna la más parecida disponible
public sealed record SolicitudCambioHabitacion(
    [Required(ErrorMessage = "Indique el motivo del cambio."), StringLength(200)] string Motivo,
    int? IdHabitacionNueva = null,
    [Range(1, 8)] byte? Adultos = null,
    [Range(0, 7)] byte? Ninos = null);

public sealed record SolicitudCancelacion(
    [Required(ErrorMessage = "Indique el motivo de la cancelación."), StringLength(300)] string Motivo,
    [RegularExpression("^(EFECTIVO|TARJETA|TRANSFERENCIA|SINPE)$")] string MetodoReembolso = "TRANSFERENCIA");

public sealed record DatosHuesped(
    [Required(ErrorMessage = "Indique el nombre del huésped."), StringLength(120), NombrePersonal] string NombreCompleto,
    [RegularExpression("^(CEDULA|DIMEX|PASAPORTE)$")] string? TipoIdentificacion = null,
    [StringLength(30), IdentificacionPersona(Opcional = true)] string? Identificacion = null,
    bool EsMenor = false);

//Salida

public sealed record AmenidadDisponible(string Codigo, string Nombre, bool EsExtra);

public sealed record HabitacionDisponible(int IdHabitacion, string Codigo, string Edificio, byte Piso, List<AmenidadDisponible> Amenidades);

//Disponibilidad agrupada por tipo. SubtotalEstimado = hospedaje de UNA habitación para todas las personas, con temporada
public sealed record DisponibilidadTipo(
    int IdTipoHabitacion, string Tipo, string? Descripcion, byte CapacidadBase, byte CapacidadMaxima,
    byte CantidadCamas, string TipoCama, decimal? MetrosCuadrados, decimal PrecioBaseNoche, decimal PrecioBasePersonaExtra,
    decimal SubtotalEstimado, int Disponibles, List<HabitacionDisponible> Habitaciones);

public sealed record ClienteReserva(int IdCliente, string NombreCompleto, string TipoIdentificacion, string Identificacion,
                                    string Correo, string? Telefono, bool EsFrecuente);

public sealed record HuespedDto(int IdHuesped, string NombreCompleto, string? TipoIdentificacion, string? Identificacion, bool EsMenor);

public sealed record LineaReservaDto(
    int IdReservaHabitacion, int IdHabitacion, string Habitacion, string TipoHabitacion, DateOnly FechaDesde, DateOnly FechaHasta,
    byte Adultos, byte Ninos, int PersonasExtra, int Noches, decimal PrecioNoche, decimal MontoTotal, string Estado,
    string? MotivoCambio, List<HuespedDto> Huespedes);

public sealed record AbonoDto(byte Numero, string Concepto, decimal MontoProgramado, decimal MontoPagado, decimal SaldoPendiente,
                              DateTime FechaLimite, string Estado, DateTime? FechaPago);

public sealed record PagoDto(int IdPago, string TipoMovimiento, string Metodo, decimal Monto, string? Referencia, bool Anulado, DateTime Fecha,
                             string? MotivoAnulacion = null, DateTime? FechaAnulacion = null);

public sealed record CancelacionDto(DateTime FechaCancelacion, int HorasAntelacion, decimal PorcentajeAplicado, bool EraClienteFrecuente,
                                    decimal MontoPagado, decimal MontoRetenido, decimal MontoReembolso, string Motivo);

public sealed record ReservaDetalle(
    int IdReserva, string CodigoReserva, string Estado, string Canal, ClienteReserva Cliente,
    DateOnly FechaEntrada, DateOnly FechaSalida, int Noches, string? Descuento,
    decimal Subtotal, decimal MontoDescuento, decimal MontoImpuesto, decimal Total,
    decimal PorcentajeAnticipo, decimal AnticipoRequerido, decimal MontoPagado, decimal SaldoAnticipo, decimal SaldoTotal,
    DateTime? FechaExpiracion, string? Observaciones, DateTime FechaCreacion,
    List<LineaReservaDto> Habitaciones, List<AbonoDto> PlanAbonos, List<PagoDto> Pagos, CancelacionDto? Cancelacion)
{
    public DevolucionCancelacionDto? DevolucionCancelacion { get; init; }
    public CondicionesPoliticaReserva? CondicionesPolitica { get; init; }
    public PreferenciaFacturaReservaDto? PreferenciaFacturacion { get; init; }
    public Hotel.LogicaNegocio.Recepcion.EstadoOperativoReserva? Operacion { get; init; }
}

public sealed record PoliticaCancelacionVigente(int Version, string Codigo, string Descripcion)
{
    // Una 014 anterior que no devuelva la columna continúa siendo estricta; nunca se abre por ausencia de configuración.
    public bool AceptacionObligatoria { get; init; } = true;
    public PoliticaCancelacionVigente() : this(0, "", "") { }
}
public sealed record CondicionesPoliticaReserva(int Version, string Codigo, string Descripcion,
    DateTime? FechaAceptacionUtc, string? Evidencia, int? IdUsuario);
public sealed record DevolucionCancelacionDto(int IdDevolucion, string Estado, decimal MaximoReembolsable,
    decimal? MontoProcesado, string Metodo, string? Motivo, DateTime FechaRegistroUtc, DateTime? FechaProcesoUtc, string Naturaleza);
public sealed record SolicitudProcesoDevolucion(
    [Required, StringLength(500)] string Motivo,
    [MontoPositivo] decimal? Monto = null,
    [RegularExpression("^(PROCESADA|FALLIDA|RECHAZADA)$")] string Estado = "PROCESADA");

public sealed record ReservaResumen(
    int IdReserva, string CodigoReserva, string Estado, string Canal, int IdCliente, string Cliente,
    DateOnly FechaEntrada, DateOnly FechaSalida, List<string> Habitaciones, decimal Total, decimal MontoPagado,
    decimal SaldoTotal, DateTime? FechaExpiracion, DateTime FechaCreacion)
{
    public Hotel.LogicaNegocio.Recepcion.EstadoOperativoReserva? Operacion { get; init; }
}

public sealed record PaginaReservas(int Total, int Pagina, int Tamano, List<ReservaResumen> Items);

//Fila de res.fn_CalculoCancelacion (simulación y resultado de la cancelación)
public sealed class CalculoCancelacion
{
    public int HorasAntelacion { get; init; }
    public string? Politica { get; init; }
    public decimal PorcentajePenalizacion { get; init; }
    public bool EsFrecuente { get; init; }
    public decimal PorcentajeAplicado { get; init; }
    public decimal MontoPagado { get; init; }
    public decimal MontoRetenido { get; init; }
    public decimal MontoReembolso { get; init; }
    public int VersionPolitica { get; init; }
    public decimal TotalReserva { get; init; }
    public decimal TotalRecibido { get; init; }
    public decimal DevolucionesAnteriores { get; init; }
    public decimal MaximoReembolsable { get; init; }
    public string? EstadoDevolucion { get; init; }
}

//Fila de res.sp_BuscarDisponibilidad (Amenidades viene como JSON)
public sealed class FilaDisponibilidad
{
    public int IdHabitacion { get; init; }
    public string Codigo { get; init; } = "";
    public string Edificio { get; init; } = "";
    public byte Piso { get; init; }
    public int IdTipoHabitacion { get; init; }
    public string Tipo { get; init; } = "";
    public string? Descripcion { get; init; }
    public byte CapacidadBase { get; init; }
    public byte CapacidadMaxima { get; init; }
    public byte CantidadCamas { get; init; }
    public string TipoCama { get; init; } = "";
    public decimal? MetrosCuadrados { get; init; }
    public decimal PrecioBaseNoche { get; init; }
    public decimal PrecioBasePersonaExtra { get; init; }
    public decimal? SubtotalEstimado { get; init; }
    public string? Amenidades { get; init; }
}
