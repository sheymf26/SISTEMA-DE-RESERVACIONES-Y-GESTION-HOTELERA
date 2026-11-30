using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Habitaciones;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Tipos, amenidades y temporadas no tienen SP de alta: se escriben con EF y la BD valida con CHECK y triggers
public sealed class RepositorioCatalogoHabitaciones(HotelDbContext db, EjecutorSp sp) : IRepositorioCatalogoHabitaciones
{
    //Tipos de habitación

    public Task<List<TipoHabitacionPublico>> ListarTiposPublicosAsync(CancellationToken ct) =>
        db.TipoHabitacion.AsNoTracking()
            .Where(t => t.Activo)
            .OrderBy(t => t.PrecioNoche)
            .Select(t => new TipoHabitacionPublico(
                t.IdTipoHabitacion, t.Nombre, t.Descripcion, t.CapacidadBase, t.CapacidadMaxima, t.CantidadCamas,
                t.TipoCama, t.MetrosCuadrados, t.PrecioNoche, t.PrecioPersonaExtra,
                t.TipoHabitacionAmenidad
                    .Where(ta => ta.IdAmenidadNavigation.Activa)
                    .OrderBy(ta => ta.IdAmenidadNavigation.Nombre)
                    .Select(ta => new AmenidadResumen(ta.IdAmenidad, ta.IdAmenidadNavigation.Codigo,
                                                      ta.IdAmenidadNavigation.Nombre, ta.IdAmenidadNavigation.Descripcion))
                    .ToList()))
            .ToListAsync(ct);

    public Task<List<TipoHabitacionDto>> ListarTiposAsync(bool incluirInactivos, CancellationToken ct) =>
        ConsultaTipos(db.TipoHabitacion.Where(t => incluirInactivos || t.Activo).OrderBy(t => t.PrecioNoche))
            .ToListAsync(ct);

    public Task<TipoHabitacionDto?> ObtenerTipoAsync(int idTipoHabitacion, CancellationToken ct) =>
        ConsultaTipos(db.TipoHabitacion.Where(t => t.IdTipoHabitacion == idTipoHabitacion)).FirstOrDefaultAsync(ct);

    public Task<bool> ExisteTipoAsync(int idTipoHabitacion, bool soloActivos, CancellationToken ct) =>
        db.TipoHabitacion.AnyAsync(t => t.IdTipoHabitacion == idTipoHabitacion && (!soloActivos || t.Activo), ct);

    public async Task<int> CrearTipoAsync(DatosTipoHabitacion d, CancellationToken ct)
    {
        var tipo = new TipoHabitacion { Activo = true };
        Copiar(d, tipo);
        db.TipoHabitacion.Add(tipo);
        await db.SaveChangesAsync(ct);
        return tipo.IdTipoHabitacion;
    }

    public async Task<bool> ActualizarTipoAsync(int idTipoHabitacion, DatosTipoHabitacion d, CancellationToken ct)
    {
        var tipo = await db.TipoHabitacion.FindAsync([idTipoHabitacion], ct);
        if (tipo is null) return false;
        Copiar(d, tipo);
        await db.SaveChangesAsync(ct);
        return true;
    }

    public async Task<bool> CambiarEstadoTipoAsync(int idTipoHabitacion, bool activo, CancellationToken ct) =>
        await db.TipoHabitacion.Where(t => t.IdTipoHabitacion == idTipoHabitacion)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.Activo, activo), ct) > 0;

    //Amenidades

    public Task<List<AmenidadDto>> ListarAmenidadesAsync(CancellationToken ct) =>
        db.Amenidad.AsNoTracking()
            .OrderBy(a => a.Nombre)
            .Select(a => new AmenidadDto(a.IdAmenidad, a.Codigo, a.Nombre, a.Descripcion, a.Activa))
            .ToListAsync(ct);

    public Task<bool> ExisteAmenidadAsync(int idAmenidad, bool soloActivas, CancellationToken ct) =>
        db.Amenidad.AnyAsync(a => a.IdAmenidad == idAmenidad && (!soloActivas || a.Activa), ct);

    public async Task<int> CrearAmenidadAsync(DatosAmenidad d, CancellationToken ct)
    {
        var amenidad = new Amenidad { Activa = true };
        Copiar(d, amenidad);
        db.Amenidad.Add(amenidad);
        await db.SaveChangesAsync(ct);
        return amenidad.IdAmenidad;
    }

    public async Task<bool> ActualizarAmenidadAsync(int idAmenidad, DatosAmenidad d, CancellationToken ct)
    {
        var amenidad = await db.Amenidad.FindAsync([idAmenidad], ct);
        if (amenidad is null) return false;
        Copiar(d, amenidad);
        await db.SaveChangesAsync(ct);
        return true;
    }

    public async Task<bool> CambiarEstadoAmenidadAsync(int idAmenidad, bool activa, CancellationToken ct) =>
        await db.Amenidad.Where(a => a.IdAmenidad == idAmenidad)
            .ExecuteUpdateAsync(s => s.SetProperty(a => a.Activa, activa), ct) > 0;

    //El SP vuelve a exigir HABITACIONES:E con @IdUsuario
    public Task ConfigurarAmenidadAsync(int idAmenidad, bool asignar, int? idTipoHabitacion, int? idHabitacion,
                                        int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_ConfigurarAmenidad", new
        {
            IdAmenidad = idAmenidad,
            Asignar = asignar,
            IdTipoHabitacion = idTipoHabitacion,
            IdHabitacion = idHabitacion,
            IdUsuario = idUsuario
        }, ct);

    //Temporadas

    public Task<List<TemporadaDto>> ListarTemporadasAsync(int? anio, CancellationToken ct) =>
        db.Temporada.AsNoTracking()
            .Where(t => anio == null || (t.FechaInicio.Year <= anio && t.FechaFin.Year >= anio))
            .OrderBy(t => t.FechaInicio)
            .Select(t => new TemporadaDto(t.IdTemporada, t.Nombre, t.Tipo, t.FechaInicio, t.FechaFin, t.PorcentajeAjuste, t.Activa))
            .ToListAsync(ct);

    public async Task<int> CrearTemporadaAsync(DatosTemporada d, CancellationToken ct)
    {
        var temporada = new Temporada { Activa = true };
        Copiar(d, temporada);
        db.Temporada.Add(temporada);
        await db.SaveChangesAsync(ct);
        return temporada.IdTemporada;
    }

    public async Task<bool> ActualizarTemporadaAsync(int idTemporada, DatosTemporada d, CancellationToken ct)
    {
        var temporada = await db.Temporada.FindAsync([idTemporada], ct);
        if (temporada is null) return false;
        Copiar(d, temporada);
        await db.SaveChangesAsync(ct);
        return true;
    }

    //Por UPDATE: así el trigger revisa traslapes al reactivar y deja el cambio en la bitácora
    public async Task<bool> CambiarEstadoTemporadaAsync(int idTemporada, bool activa, CancellationToken ct) =>
        await db.Temporada.Where(t => t.IdTemporada == idTemporada)
            .ExecuteUpdateAsync(s => s.SetProperty(t => t.Activa, activa), ct) > 0;

    //Apoyo

    //Ordenar ANTES de llamar: EF no traduce un OrderBy sobre el DTO ya proyectado
    private static IQueryable<TipoHabitacionDto> ConsultaTipos(IQueryable<TipoHabitacion> tipos) =>
        tipos.AsNoTracking().Select(t => new TipoHabitacionDto(
            t.IdTipoHabitacion, t.Nombre, t.CapacidadBase, t.CapacidadMaxima, t.CantidadCamas, t.TipoCama,
            t.MetrosCuadrados, t.PrecioNoche, t.PrecioPersonaExtra, t.CodigoCabys, t.Descripcion, t.Activo,
            t.Habitacion.Count(h => h.Activa),
            t.TipoHabitacionAmenidad
                .OrderBy(ta => ta.IdAmenidadNavigation.Nombre)
                .Select(ta => new AmenidadResumen(ta.IdAmenidad, ta.IdAmenidadNavigation.Codigo,
                                                  ta.IdAmenidadNavigation.Nombre, ta.IdAmenidadNavigation.Descripcion))
                .ToList()));

    private static void Copiar(DatosTipoHabitacion d, TipoHabitacion t)
    {
        t.Nombre = d.Nombre.Trim();
        t.CapacidadBase = d.CapacidadBase;
        t.CapacidadMaxima = d.CapacidadMaxima;
        t.CantidadCamas = d.CantidadCamas;
        t.TipoCama = d.TipoCama;
        t.MetrosCuadrados = d.MetrosCuadrados;
        t.PrecioNoche = d.PrecioNoche;
        t.PrecioPersonaExtra = d.PrecioPersonaExtra;
        t.CodigoCabys = d.CodigoCabys;
        t.Descripcion = string.IsNullOrWhiteSpace(d.Descripcion) ? null : d.Descripcion.Trim();
    }

    private static void Copiar(DatosAmenidad d, Amenidad a)
    {
        a.Codigo = d.Codigo.Trim().ToUpperInvariant();
        a.Nombre = d.Nombre.Trim();
        a.Descripcion = string.IsNullOrWhiteSpace(d.Descripcion) ? null : d.Descripcion.Trim();
    }

    private static void Copiar(DatosTemporada d, Temporada t)
    {
        t.Nombre = d.Nombre.Trim();
        t.Tipo = d.Tipo;
        t.FechaInicio = d.FechaInicio;
        t.FechaFin = d.FechaFin;
        t.PorcentajeAjuste = d.PorcentajeAjuste;
    }
}
