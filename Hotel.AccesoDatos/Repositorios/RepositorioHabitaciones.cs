using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Habitaciones;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

public sealed partial class RepositorioHabitaciones(HotelDbContext db, EjecutorSp sp, IRepositorioCatalogoHabitaciones catalogo) : IRepositorioHabitaciones
{
    private static DateOnly Hoy => DateOnly.FromDateTime(DateTime.Today);

    public Task<List<EdificioDto>> ListarEdificiosAsync(CancellationToken ct) =>
        db.Edificio.AsNoTracking()
            .OrderBy(e => e.Numero)
            .Select(e => new EdificioDto(e.IdEdificio, e.Numero, e.Codigo, e.Nombre,
                e.Piso.OrderBy(p => p.Numero)
                    .Select(p => new PisoDto(p.IdPiso, p.Numero, p.Habitacion.Count(h => h.Activa)))
                    .ToList()))
            .ToListAsync(ct);

    public Task<List<OcupacionEdificio>> ObtenerOcupacionAsync(CancellationToken ct) =>
        db.vw_OcupacionHoy.AsNoTracking()
            .OrderBy(o => o.Edificio)
            .Select(o => new OcupacionEdificio(o.Edificio, o.TotalHabitaciones ?? 0, o.Ocupadas ?? 0, o.EnLimpieza ?? 0,
                                               o.FueraDeServicio ?? 0, o.ReservadasHoy ?? 0, o.PorcentajeOcupacion ?? 0))
            .ToListAsync(ct);

    //Habitaciones

    public Task<List<HabitacionResumen>> ListarHabitacionesAsync(FiltroHabitaciones f, CancellationToken ct)
    {
        var consulta = db.Habitacion.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(f.Edificio))
        {
            var edificio = f.Edificio.Trim().ToUpperInvariant();
            consulta = consulta.Where(h => h.IdPisoNavigation.IdEdificioNavigation.Codigo == edificio);
        }
        if (f.Piso is { } piso) consulta = consulta.Where(h => h.IdPisoNavigation.Numero == piso);
        if (f.IdTipoHabitacion is { } tipo) consulta = consulta.Where(h => h.IdTipoHabitacion == tipo);
        if (!string.IsNullOrWhiteSpace(f.Estado))
        {
            var estado = f.Estado.Trim().ToUpperInvariant();
            consulta = consulta.Where(h => h.Estado == estado);
        }
        if (f.Activa is { } activa) consulta = consulta.Where(h => h.Activa == activa);

        return Resumen(consulta.OrderBy(h => h.Codigo)).ToListAsync(ct);
    }

    public async Task<HabitacionDetalle?> ObtenerHabitacionAsync(int idHabitacion, CancellationToken ct)
    {
        var datos = await db.Habitacion.AsNoTracking()
            .Where(h => h.IdHabitacion == idHabitacion)
            .Select(h => new
            {
                h.IdTipoHabitacionNavigation.CapacidadBase,
                h.IdTipoHabitacionNavigation.CapacidadMaxima,
                h.IdTipoHabitacionNavigation.PrecioNoche
            })
            .FirstOrDefaultAsync(ct);
        if (datos is null) return null;

        var resumen = await Resumen(db.Habitacion.AsNoTracking().Where(h => h.IdHabitacion == idHabitacion)).FirstAsync(ct);

        //La vista ya junta las amenidades del tipo con los extras de la habitación
        var amenidades = await db.vw_AmenidadesHabitacion.AsNoTracking()
            .Where(a => a.IdHabitacion == idHabitacion)
            .OrderBy(a => a.Nombre)
            .Select(a => new AmenidadHabitacion(a.IdAmenidad, a.Codigo, a.Nombre, a.EsExtra == true))
            .ToListAsync(ct);

        var bloqueos = await ListarBloqueosAsync(idHabitacion, soloVigentes: true, ct);

        return new HabitacionDetalle(resumen, datos.CapacidadBase, datos.CapacidadMaxima, datos.PrecioNoche, amenidades, bloqueos);
    }

    public Task<bool> ExisteHabitacionAsync(int idHabitacion, CancellationToken ct) =>
        db.Habitacion.AnyAsync(h => h.IdHabitacion == idHabitacion, ct);

    public Task CambiarEstadoHabitacionAsync(int idHabitacion, string estado, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_CambiarEstadoHabitacion",
            new { IdHabitacion = idHabitacion, Estado = estado, IdUsuario = idUsuario }, ct);

    //rol_api no tiene UPDATE sobre hab.Habitacion: va por procedimiento (que además revisa reservas vigentes)
    public Task CambiarTipoHabitacionAsync(int idHabitacion, int idTipoHabitacion, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_CambiarTipoHabitacion",
            new { IdHabitacion = idHabitacion, IdTipoHabitacion = idTipoHabitacion, IdUsuario = idUsuario }, ct);

    public Task CambiarActivaHabitacionAsync(int idHabitacion, bool activa, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_CambiarActivaHabitacion",
            new { IdHabitacion = idHabitacion, Activa = activa, IdUsuario = idUsuario }, ct);

    //Bloqueos

    public Task<List<BloqueoDto>> ListarBloqueosAsync(int idHabitacion, bool soloVigentes, CancellationToken ct) =>
        db.BloqueoHabitacion.AsNoTracking()
            .Where(b => b.IdHabitacion == idHabitacion && (!soloVigentes || (b.Activo && b.FechaHasta > Hoy)))
            .OrderBy(b => b.FechaDesde)
            .Select(b => new BloqueoDto(b.IdBloqueo, b.FechaDesde, b.FechaHasta, b.Motivo, b.Activo,
                                        db.Persona.Where(p => p.IdPersona == b.CreadoPor).Select(p => p.Nombre + " " + p.Apellidos).FirstOrDefault(),
                                        b.FechaCreacion))
            .ToListAsync(ct);

    public async Task<int> CrearBloqueoAsync(int idHabitacion, SolicitudBloqueo d, int idUsuario, CancellationToken ct)
    {
        var bloqueo = new BloqueoHabitacion
        {
            IdHabitacion = idHabitacion,
            FechaDesde = d.FechaDesde,
            FechaHasta = d.FechaHasta,
            Motivo = d.Motivo.Trim(),
            Activo = true,
            CreadoPor = idUsuario
        };
        db.BloqueoHabitacion.Add(bloqueo);
        await db.SaveChangesAsync(ct);
        return bloqueo.IdBloqueo;
    }

    public async Task<bool> AnularBloqueoAsync(int idHabitacion, int idBloqueo, CancellationToken ct) =>
        await db.BloqueoHabitacion
            .Where(b => b.IdBloqueo == idBloqueo && b.IdHabitacion == idHabitacion && b.Activo)
            .ExecuteUpdateAsync(s => s.SetProperty(b => b.Activo, false), ct) > 0;

    //Ordenar ANTES de llamar: EF no traduce un OrderBy sobre el DTO ya proyectado
    private static IQueryable<HabitacionResumen> Resumen(IQueryable<Habitacion> habitaciones) =>
        habitaciones.Select(h => new HabitacionResumen(
            h.IdHabitacion, h.Codigo, h.IdPisoNavigation.IdEdificioNavigation.Codigo, h.IdPisoNavigation.Numero,
            h.NumeroEnPiso, h.IdTipoHabitacion, h.IdTipoHabitacionNavigation.Nombre, h.Estado, h.Activa));
}
