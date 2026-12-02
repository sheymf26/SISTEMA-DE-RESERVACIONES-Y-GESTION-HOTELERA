using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Habitaciones;

//Tipos de habitación, amenidades y temporadas (módulo HABITACIONES) + catálogo público para la app
public sealed class ServicioCatalogoHabitaciones(IRepositorioCatalogoHabitaciones repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    //Catálogo público

    public Task<List<TipoHabitacionPublico>> ListarTiposPublicosAsync(CancellationToken ct) => repo.ListarTiposPublicosAsync(ct);

    //Tipos de habitación

    public Task<List<TipoHabitacionDto>> ListarTiposAsync(bool incluirInactivos, CancellationToken ct) =>
        repo.ListarTiposAsync(incluirInactivos, ct);

    public async Task<TipoHabitacionDto> ObtenerTipoAsync(int idTipoHabitacion, CancellationToken ct) =>
        await repo.ObtenerTipoAsync(idTipoHabitacion, ct) ?? throw TipoNoExiste();

    public Task<int> CrearTipoAsync(DatosTipoHabitacion datos, CancellationToken ct) => repo.CrearTipoAsync(datos, ct);

    //El precio nuevo solo aplica a reservas futuras: las hechas tienen su precio por noche congelado
    public async Task ActualizarTipoAsync(int idTipoHabitacion, DatosTipoHabitacion datos, CancellationToken ct)
    {
        if (!await repo.ActualizarTipoAsync(idTipoHabitacion, datos, ct)) throw TipoNoExiste();
    }

    public async Task CambiarEstadoTipoAsync(int idTipoHabitacion, bool activo, CancellationToken ct)
    {
        if (!await repo.CambiarEstadoTipoAsync(idTipoHabitacion, activo, ct)) throw TipoNoExiste();
    }

    public async Task ConfigurarAmenidadTipoAsync(int idTipoHabitacion, int idAmenidad, bool asignar, CancellationToken ct)
    {
        if (!await repo.ExisteTipoAsync(idTipoHabitacion, soloActivos: false, ct)) throw TipoNoExiste();
        await ExigirAmenidadAsync(idAmenidad, asignar, ct);
        await repo.ConfigurarAmenidadAsync(idAmenidad, asignar, idTipoHabitacion, null, IdUsuario, ct);
    }

    //Amenidades

    public Task<List<AmenidadDto>> ListarAmenidadesAsync(CancellationToken ct) => repo.ListarAmenidadesAsync(ct);

    public Task<int> CrearAmenidadAsync(DatosAmenidad datos, CancellationToken ct) => repo.CrearAmenidadAsync(datos, ct);

    public async Task ActualizarAmenidadAsync(int idAmenidad, DatosAmenidad datos, CancellationToken ct)
    {
        if (!await repo.ActualizarAmenidadAsync(idAmenidad, datos, ct)) throw AmenidadNoExiste();
    }

    public async Task CambiarEstadoAmenidadAsync(int idAmenidad, bool activa, CancellationToken ct)
    {
        if (!await repo.CambiarEstadoAmenidadAsync(idAmenidad, activa, ct)) throw AmenidadNoExiste();
    }

    //Para asignar se exige una amenidad activa; para quitar basta con que exista
    internal async Task ExigirAmenidadAsync(int idAmenidad, bool asignar, CancellationToken ct)
    {
        if (!await repo.ExisteAmenidadAsync(idAmenidad, soloActivas: asignar, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado,
                asignar ? "La amenidad no existe o está inactiva." : "La amenidad no existe.");
    }

    //Temporadas

    public Task<List<TemporadaDto>> ListarTemporadasAsync(int? anio, CancellationToken ct) => repo.ListarTemporadasAsync(anio, ct);

    //Traslapes y signo del porcentaje los valida la BD (trg_Temporada_Validar y CK_Temporada_Ajuste)
    public Task<int> CrearTemporadaAsync(DatosTemporada datos, CancellationToken ct) => repo.CrearTemporadaAsync(datos, ct);

    public async Task ActualizarTemporadaAsync(int idTemporada, DatosTemporada datos, CancellationToken ct)
    {
        if (!await repo.ActualizarTemporadaAsync(idTemporada, datos, ct)) throw TemporadaNoExiste();
    }

    public async Task CambiarEstadoTemporadaAsync(int idTemporada, bool activa, CancellationToken ct)
    {
        if (!await repo.CambiarEstadoTemporadaAsync(idTemporada, activa, ct)) throw TemporadaNoExiste();
    }

    private static ExcepcionNegocio TipoNoExiste() => new(TipoError.NoEncontrado, "El tipo de habitación no existe.");
    private static ExcepcionNegocio AmenidadNoExiste() => new(TipoError.NoEncontrado, "La amenidad no existe.");
    private static ExcepcionNegocio TemporadaNoExiste() => new(TipoError.NoEncontrado, "La temporada no existe.");
}
