namespace Hotel.LogicaNegocio.Habitaciones;

//Catálogo: tipos de habitación, amenidades y temporadas
public interface IRepositorioCatalogoHabitaciones
{
    Task<List<TipoHabitacionPublico>> ListarTiposPublicosAsync(CancellationToken ct);

    Task<List<TipoHabitacionDto>> ListarTiposAsync(bool incluirInactivos, CancellationToken ct);
    Task<TipoHabitacionDto?> ObtenerTipoAsync(int idTipoHabitacion, CancellationToken ct);
    Task<bool> ExisteTipoAsync(int idTipoHabitacion, bool soloActivos, CancellationToken ct);
    Task<int> CrearTipoAsync(DatosTipoHabitacion datos, CancellationToken ct);
    Task<bool> ActualizarTipoAsync(int idTipoHabitacion, DatosTipoHabitacion datos, CancellationToken ct);
    Task<bool> CambiarEstadoTipoAsync(int idTipoHabitacion, bool activo, CancellationToken ct);

    Task<List<AmenidadDto>> ListarAmenidadesAsync(CancellationToken ct);
    Task<bool> ExisteAmenidadAsync(int idAmenidad, bool soloActivas, CancellationToken ct);
    Task<int> CrearAmenidadAsync(DatosAmenidad datos, CancellationToken ct);
    Task<bool> ActualizarAmenidadAsync(int idAmenidad, DatosAmenidad datos, CancellationToken ct);
    Task<bool> CambiarEstadoAmenidadAsync(int idAmenidad, bool activa, CancellationToken ct);
    //hab.sp_ConfigurarAmenidad: a un tipo (todas sus habitaciones) o a una habitación puntual
    Task ConfigurarAmenidadAsync(int idAmenidad, bool asignar, int? idTipoHabitacion, int? idHabitacion, int idUsuario, CancellationToken ct);

    Task<List<TemporadaDto>> ListarTemporadasAsync(int? anio, CancellationToken ct);
    Task<int> CrearTemporadaAsync(DatosTemporada datos, CancellationToken ct);
    Task<bool> ActualizarTemporadaAsync(int idTemporada, DatosTemporada datos, CancellationToken ct);
    Task<bool> CambiarEstadoTemporadaAsync(int idTemporada, bool activa, CancellationToken ct);
}

//Operación: edificios, habitaciones, estados y bloqueos
public interface IRepositorioHabitaciones
{
    Task<PaginaHabitaciones> ListarGestionAsync(FiltroGestionHabitaciones filtro, CancellationToken ct);
    Task<HabitacionGestionDto> ObtenerGestionAsync(int id, CancellationToken ct);
    Task<CatalogosHabitaciones> CatalogosGestionAsync(CancellationToken ct);
    Task<HabitacionGestionDto> CrearGestionAsync(CrearHabitacion solicitud, int usuario, CancellationToken ct);
    Task<HabitacionGestionDto> EditarGestionAsync(int id, EditarHabitacion solicitud, int usuario, CancellationToken ct);
    Task<HabitacionGestionDto> AgregarFotoAsync(int id, string version, string archivo, bool principal, int usuario, CancellationToken ct);
    Task<HabitacionGestionDto> CambiarFotoAsync(int id, int foto, string version, bool eliminar, int usuario, CancellationToken ct);
    Task<ArchivoFoto> ArchivoAsync(int id, int foto, CancellationToken ct);
    Task<List<EdificioDto>> ListarEdificiosAsync(CancellationToken ct);
    Task<List<OcupacionEdificio>> ObtenerOcupacionAsync(CancellationToken ct);

    Task<List<HabitacionResumen>> ListarHabitacionesAsync(FiltroHabitaciones filtro, CancellationToken ct);
    Task<HabitacionDetalle?> ObtenerHabitacionAsync(int idHabitacion, CancellationToken ct);
    Task<bool> ExisteHabitacionAsync(int idHabitacion, CancellationToken ct);
    Task CambiarEstadoHabitacionAsync(int idHabitacion, string estado, int idUsuario, CancellationToken ct);
    Task CambiarTipoHabitacionAsync(int idHabitacion, int idTipoHabitacion, int idUsuario, CancellationToken ct);
    Task CambiarActivaHabitacionAsync(int idHabitacion, bool activa, int idUsuario, CancellationToken ct);

    Task<List<BloqueoDto>> ListarBloqueosAsync(int idHabitacion, bool soloVigentes, CancellationToken ct);
    Task<int> CrearBloqueoAsync(int idHabitacion, SolicitudBloqueo datos, int idUsuario, CancellationToken ct);
    Task<bool> AnularBloqueoAsync(int idHabitacion, int idBloqueo, CancellationToken ct);
}
