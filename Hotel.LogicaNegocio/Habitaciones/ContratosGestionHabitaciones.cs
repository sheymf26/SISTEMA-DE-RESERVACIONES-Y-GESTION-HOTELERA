using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Habitaciones;

public sealed record FiltroGestionHabitaciones(
    int? IdEdificio = null, int? Piso = null, int? IdTipoHabitacion = null,
    string? Estado = null, [Range(1, 10000)] int Pagina = 1, [Range(1, 48)] int Tamano = 12);
public sealed record PaginaHabitaciones(IReadOnlyList<HabitacionGestionDto> Elementos, int Total, int Pagina, int Tamano);
public sealed record AmenidadGestionDto(int IdAmenidad, string Nombre);
public sealed record FotoDto(int IdFoto, string Url, bool EsPrincipal, int OrdenVisualizacion);
public sealed record TipoHabitacionGestionDto(
    int IdTipoHabitacion, string Nombre, byte CapacidadBase, byte CapacidadMaxima,
    byte? CantidadCamas, string? TipoCama, decimal PrecioNoche, decimal? MetrosCuadrados,
    string? Descripcion, bool Activo, IReadOnlyList<AmenidadGestionDto> Amenidades);
public sealed record EdificioGestionDto(int IdEdificio, string Codigo, string Nombre);
public sealed record PisoGestionDto(int IdPiso, int IdEdificio, byte Numero);
public sealed record UbicacionDto(int IdPiso, byte NumeroEnPiso);
public sealed record CatalogosHabitaciones(
    IReadOnlyList<EdificioGestionDto> Edificios, IReadOnlyList<PisoGestionDto> Pisos,
    IReadOnlyList<TipoHabitacionGestionDto> Tipos, IReadOnlyList<AmenidadGestionDto> Amenidades,
    IReadOnlyList<UbicacionDto> UbicacionesDisponibles, IReadOnlyList<string> Estados);
public sealed record HabitacionGestionDto(
    int IdHabitacion, string Codigo, int IdEdificio, string Edificio, int IdPiso, byte Piso,
    byte NumeroEnPiso, TipoHabitacionGestionDto Tipo, string Estado, bool Activa, string RowVersion,
    IReadOnlyList<AmenidadGestionDto> AmenidadesEspecificas, IReadOnlyList<FotoDto> Fotos);
public sealed record CrearHabitacion(
    [Range(1, int.MaxValue)] int IdEdificio,
    [Range(1, int.MaxValue)] int IdPiso,
    [Range(1, 10)] byte NumeroEnPiso,
    [Range(1, int.MaxValue)] int IdTipoHabitacion,
    [Required] string Estado,
    [Required, MaxLength(100)] int[] Amenidades);
public sealed record EditarHabitacion(
    [Range(1, int.MaxValue)] int IdTipoHabitacion, bool Activa,
    [Required] string Estado, [Required] string RowVersion,
    [Required, MaxLength(100)] int[] Amenidades);
public sealed record VersionHabitacion([Required] string RowVersion);
public sealed record ArchivoFoto(string RutaArchivo, string TipoContenido);
