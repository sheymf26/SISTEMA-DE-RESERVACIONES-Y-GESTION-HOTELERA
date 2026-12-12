using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Habitaciones;

//Solo formato de entrada: capacidades, precios, traslapes, etc. los valida la BD (CHECK y triggers)

//Entrada

public sealed record DatosTipoHabitacion(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(40)] string Nombre,
    [Range(1, 8, ErrorMessage = "La capacidad base debe estar entre 1 y 8.")] byte CapacidadBase,
    [Range(1, 8, ErrorMessage = "La capacidad máxima debe estar entre 1 y 8.")] byte CapacidadMaxima,
    [Range(1, 4, ErrorMessage = "La cantidad de camas debe estar entre 1 y 4.")] byte CantidadCamas,
    [Required, RegularExpression("^(INDIVIDUAL|MATRIMONIAL|QUEEN|KING)$",
        ErrorMessage = "El tipo de cama debe ser INDIVIDUAL, MATRIMONIAL, QUEEN o KING.")] string TipoCama,
    [MontoPositivo] decimal PrecioNoche,
    [MontoPositivo(PermiteCero = true)] decimal PrecioPersonaExtra,
    decimal? MetrosCuadrados = null,
    [RegularExpression(@"^\d{13}$", ErrorMessage = "El código CABYS tiene 13 dígitos.")] string? CodigoCabys = null,
    [StringLength(300)] string? Descripcion = null,
    [StringLength(500)] string? MotivoCambio = null) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (CapacidadMaxima < CapacidadBase) yield return new("La capacidad máxima no puede ser menor a la base.", [nameof(CapacidadMaxima)]);
        if (MetrosCuadrados is { } area && (area <= 0 || area > 9999.99m || decimal.Round(area, 2) != area)) yield return new("El área debe estar entre 0,01 y 9999,99, con hasta dos decimales.", [nameof(MetrosCuadrados)]);
    }
}   // motivo para el Jefe General si la tarifa cambia más del 15 %

public sealed record DatosAmenidad(
    [Required(ErrorMessage = "Indique el código."), RegularExpression("^[A-Za-z0-9_]{2,30}$",
        ErrorMessage = "El código debe tener de 2 a 30 caracteres: letras, números o guion bajo.")] string Codigo,
    [Required(ErrorMessage = "Indique el nombre."), StringLength(60)] string Nombre,
    [StringLength(200)] string? Descripcion = null);

public sealed record DatosTemporada(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(60)] string Nombre,
    [Required, RegularExpression("^(ALTA|BAJA)$", ErrorMessage = "El tipo debe ser ALTA o BAJA.")] string Tipo,
    DateOnly FechaInicio,
    [FechaPosterior(nameof(FechaInicio), PermiteIgual = true)] DateOnly FechaFin,
    decimal PorcentajeAjuste) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (PorcentajeAjuste < -90 || PorcentajeAjuste > 200 || decimal.Round(PorcentajeAjuste, 2) != PorcentajeAjuste || (Tipo == "ALTA" && PorcentajeAjuste <= 0) || (Tipo == "BAJA" && PorcentajeAjuste >= 0))
            yield return new("Temporada alta requiere ajuste positivo (hasta 200 %) y baja negativo (desde -90 %), con hasta dos decimales.", [nameof(PorcentajeAjuste)]);
    }
}

public sealed record SolicitudBloqueo(
    DateOnly FechaDesde,
    [FechaPosterior(nameof(FechaDesde), PermiteIgual = true)] DateOnly FechaHasta,
    [Required(ErrorMessage = "Indique el motivo."), StringLength(200)] string Motivo);

public sealed record SolicitudEstadoHabitacion(
    [Required, RegularExpression("^(DISPONIBLE|OCUPADA|LIMPIEZA|MANTENIMIENTO|FUERA_SERVICIO)$",
        ErrorMessage = "Estado inválido: DISPONIBLE, LIMPIEZA, MANTENIMIENTO o FUERA_SERVICIO.")] string Estado);

public sealed record SolicitudTipoDeHabitacion(
    [Range(1, int.MaxValue, ErrorMessage = "Indique el tipo de habitación.")] int IdTipoHabitacion);

//Activar o desactivar un registro de catálogo (no se borran: pueden estar en reservas o facturas)
public sealed record SolicitudActivo(bool Activo);

//Filtros de GET /api/habitaciones (todos opcionales)
public sealed class FiltroHabitaciones
{
    public string? Edificio { get; init; }        // código A-D
    public byte? Piso { get; init; }
    public int? IdTipoHabitacion { get; init; }
    public string? Estado { get; init; }
    public bool? Activa { get; init; }
}

//Salida

public sealed record AmenidadResumen(int IdAmenidad, string Codigo, string Nombre, string? Descripcion);

public sealed record AmenidadDto(int IdAmenidad, string Codigo, string Nombre, string? Descripcion, bool Activa);

public sealed record TipoHabitacionDto(
    int IdTipoHabitacion, string Nombre, byte CapacidadBase, byte CapacidadMaxima, byte? CantidadCamas, string? TipoCama,
    decimal? MetrosCuadrados, decimal PrecioNoche, decimal PrecioPersonaExtra, string? CodigoCabys, string? Descripcion,
    bool Activo, int HabitacionesActivas, List<AmenidadResumen> Amenidades);

//Lo que ve la app de clientes: sin datos internos (CABYS, estado, conteos)
public sealed record TipoHabitacionPublico(
    int IdTipoHabitacion, string Nombre, string? Descripcion, byte CapacidadBase, byte CapacidadMaxima,
    byte? CantidadCamas, string? TipoCama, decimal? MetrosCuadrados, decimal PrecioNoche, decimal PrecioPersonaExtra,
    List<AmenidadResumen> Amenidades);

public sealed record TemporadaDto(
    int IdTemporada, string Nombre, string Tipo, DateOnly FechaInicio, DateOnly FechaFin, decimal PorcentajeAjuste, bool Activa);

public sealed record PisoDto(int IdPiso, byte Numero, int HabitacionesActivas);

public sealed record EdificioDto(int IdEdificio, byte Numero, string Codigo, string Nombre, List<PisoDto> Pisos);

public sealed record HabitacionResumen(
    int IdHabitacion, string Codigo, string Edificio, byte Piso, byte NumeroEnPiso,
    int IdTipoHabitacion, string TipoHabitacion, string Estado, bool Activa);

public sealed record AmenidadHabitacion(int IdAmenidad, string Codigo, string Nombre, bool EsExtra);

public sealed record BloqueoDto(
    int IdBloqueo, DateOnly FechaDesde, DateOnly FechaHasta, string Motivo, bool Activo, string? CreadoPor, DateTime FechaCreacion);

public sealed record HabitacionDetalle(
    HabitacionResumen Habitacion, byte CapacidadBase, byte CapacidadMaxima, decimal PrecioNoche,
    List<AmenidadHabitacion> Amenidades, List<BloqueoDto> BloqueosVigentes);

//Fila de hab.vw_OcupacionHoy
public sealed record OcupacionEdificio(
    string Edificio, int TotalHabitaciones, int Ocupadas, int EnLimpieza, int FueraDeServicio,
    int ReservadasHoy, decimal PorcentajeOcupacion);
