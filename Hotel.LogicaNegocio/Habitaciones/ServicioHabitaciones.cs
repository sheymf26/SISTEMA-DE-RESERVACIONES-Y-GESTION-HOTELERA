using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Habitaciones;

//Operación diaria de las habitaciones (módulo HABITACIONES)
public sealed class ServicioHabitaciones(
    IRepositorioHabitaciones repo,
    IRepositorioCatalogoHabitaciones catalogo,
    ServicioCatalogoHabitaciones servicioCatalogo,
    IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<List<EdificioDto>> ListarEdificiosAsync(CancellationToken ct) => repo.ListarEdificiosAsync(ct);

    public Task<List<OcupacionEdificio>> ObtenerOcupacionAsync(CancellationToken ct) => repo.ObtenerOcupacionAsync(ct);

    public Task<List<HabitacionResumen>> ListarAsync(FiltroHabitaciones filtro, CancellationToken ct) =>
        repo.ListarHabitacionesAsync(filtro, ct);

    public async Task<HabitacionDetalle> ObtenerAsync(int idHabitacion, CancellationToken ct) =>
        await repo.ObtenerHabitacionAsync(idHabitacion, ct) ?? throw HabitacionNoExiste();

    //Las reglas (OCUPADA solo por check-in, huésped hospedado, reservas futuras) están en hab.sp_CambiarEstadoHabitacion
    public async Task CambiarEstadoAsync(int idHabitacion, string estado, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        await repo.CambiarEstadoHabitacionAsync(idHabitacion, estado, IdUsuario, ct);
    }

    //Cambiar el tipo cambia capacidad y precio: no se permite con reservas vigentes en la habitación
    public async Task CambiarTipoAsync(int idHabitacion, int idTipoHabitacion, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        if (!await catalogo.ExisteTipoAsync(idTipoHabitacion, soloActivos: true, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El tipo de habitación no existe o está inactivo.");
        await ExigirSinReservasAsync(idHabitacion, "cambiar su tipo", ct);
        await repo.CambiarTipoHabitacionAsync(idHabitacion, idTipoHabitacion, ct);
    }

    public async Task CambiarActivaAsync(int idHabitacion, bool activa, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        if (!activa) await ExigirSinReservasAsync(idHabitacion, "desactivarla", ct);
        await repo.CambiarActivaHabitacionAsync(idHabitacion, activa, ct);
    }

    //Amenidad extra de una habitación puntual (además de las de su tipo)
    public async Task ConfigurarAmenidadAsync(int idHabitacion, int idAmenidad, bool asignar, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        await servicioCatalogo.ExigirAmenidadAsync(idAmenidad, asignar, ct);
        await catalogo.ConfigurarAmenidadAsync(idAmenidad, asignar, null, idHabitacion, IdUsuario, ct);
    }

    //Bloqueos (mantenimiento programado)

    public async Task<List<BloqueoDto>> ListarBloqueosAsync(int idHabitacion, bool soloVigentes, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        return await repo.ListarBloqueosAsync(idHabitacion, soloVigentes, ct);
    }

    //Si hay reservas en ese rango, trg_Bloqueo_Validar lo rechaza (50012)
    public async Task<int> CrearBloqueoAsync(int idHabitacion, SolicitudBloqueo datos, CancellationToken ct)
    {
        await ExigirHabitacionAsync(idHabitacion, ct);
        if (datos.FechaDesde < DateOnly.FromDateTime(DateTime.Today))
            throw new ExcepcionNegocio(TipoError.Validacion, "No se puede bloquear una habitación en fechas pasadas.");
        return await repo.CrearBloqueoAsync(idHabitacion, datos, IdUsuario, ct);
    }

    public async Task AnularBloqueoAsync(int idHabitacion, int idBloqueo, CancellationToken ct)
    {
        if (!await repo.AnularBloqueoAsync(idHabitacion, idBloqueo, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El bloqueo no existe o ya fue anulado.");
    }

    private async Task ExigirHabitacionAsync(int idHabitacion, CancellationToken ct)
    {
        if (!await repo.ExisteHabitacionAsync(idHabitacion, ct)) throw HabitacionNoExiste();
    }

    private async Task ExigirSinReservasAsync(int idHabitacion, string accion, CancellationToken ct)
    {
        if (await repo.TieneReservasVigentesAsync(idHabitacion, ct))
            throw new ExcepcionNegocio(TipoError.Conflicto,
                $"La habitación tiene reservaciones vigentes: reubíquelas antes de {accion}.");
    }

    private static ExcepcionNegocio HabitacionNoExiste() => new(TipoError.NoEncontrado, "La habitación no existe.");
}
