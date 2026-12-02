using System.Data;
using System.Text.Json;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Habitaciones;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

public sealed partial class RepositorioHabitaciones
{
    private IQueryable<Habitacion> Consulta => db.Habitacion.AsNoTracking()
        .Include(h => h.IdPisoNavigation).ThenInclude(p => p.IdEdificioNavigation)
        .Include(h => h.IdTipoHabitacionNavigation).ThenInclude(t => t.TipoHabitacionAmenidad).ThenInclude(a => a.IdAmenidadNavigation)
        .Include(h => h.HabitacionAmenidad).ThenInclude(a => a.IdAmenidadNavigation)
        .AsSplitQuery();

    public async Task<PaginaHabitaciones> ListarGestionAsync(FiltroGestionHabitaciones filtro, CancellationToken ct)
    {
        var consulta = Consulta;
        if (filtro.IdEdificio.HasValue) consulta = consulta.Where(h => h.IdPisoNavigation.IdEdificio == filtro.IdEdificio);
        if (filtro.Piso.HasValue) consulta = consulta.Where(h => h.IdPisoNavigation.Numero == filtro.Piso);
        if (filtro.IdTipoHabitacion.HasValue) consulta = consulta.Where(h => h.IdTipoHabitacion == filtro.IdTipoHabitacion);
        if (filtro.Estado is not null) consulta = consulta.Where(h => h.Estado == filtro.Estado);
        var total = await consulta.CountAsync(ct);
        var habitaciones = await consulta.OrderBy(h => h.Codigo)
            .Skip((filtro.Pagina - 1) * filtro.Tamano).Take(filtro.Tamano).ToListAsync(ct);
        var ids = habitaciones.Select(h => h.IdHabitacion).ToArray();
        var fotos = await db.HabitacionFoto.AsNoTracking().Where(f => ids.Contains(f.IdHabitacion))
            .OrderBy(f => f.OrdenVisualizacion).ThenBy(f => f.IdFoto).ToListAsync(ct);
        return new(habitaciones.Select(h => Mapear(h, fotos)).ToList(), total, filtro.Pagina, filtro.Tamano);
    }

    public async Task<HabitacionGestionDto> ObtenerGestionAsync(int id, CancellationToken ct)
    {
        var habitacion = await Consulta.SingleOrDefaultAsync(h => h.IdHabitacion == id, ct) ?? throw NoEncontrada();
        var fotos = await db.HabitacionFoto.AsNoTracking().Where(f => f.IdHabitacion == id)
            .OrderBy(f => f.OrdenVisualizacion).ThenBy(f => f.IdFoto).ToListAsync(ct);
        return Mapear(habitacion, fotos);
    }

    public async Task<CatalogosHabitaciones> CatalogosGestionAsync(CancellationToken ct)
    {
        var estructura = await ListarEdificiosAsync(ct);
        var edificios = estructura.Select(e => new EdificioGestionDto(e.IdEdificio, e.Codigo, e.Nombre)).ToList();
        var pisos = estructura.SelectMany(e => e.Pisos.Select(p => new PisoGestionDto(p.IdPiso, e.IdEdificio, p.Numero))).ToList();
        var tipos = await catalogo.ListarTiposAsync(true, ct);
        var amenidades = (await catalogo.ListarAmenidadesAsync(ct)).Where(a => a.Activa)
            .Select(a => new AmenidadGestionDto(a.IdAmenidad, a.Nombre)).ToList();
        var ocupadas = await db.Habitacion.AsNoTracking().Select(h => new { h.IdPiso, h.NumeroEnPiso }).ToListAsync(ct);
        var disponibles = pisos.SelectMany(p => Enumerable.Range(1, 10)
            .Where(n => !ocupadas.Any(h => h.IdPiso == p.IdPiso && h.NumeroEnPiso == n))
            .Select(n => new UbicacionDto(p.IdPiso, (byte)n))).ToList();
        return new(edificios, pisos, tipos.Select(t => new TipoHabitacionGestionDto(t.IdTipoHabitacion, t.Nombre, t.CapacidadBase, t.CapacidadMaxima, t.CantidadCamas, t.TipoCama, t.PrecioNoche, t.MetrosCuadrados, t.Descripcion, t.Activo, t.Amenidades.Select(a => new AmenidadGestionDto(a.IdAmenidad, a.Nombre)).ToList())).ToList(), amenidades, disponibles, ServicioHabitaciones.Estados);
    }

    public async Task<HabitacionGestionDto> CrearGestionAsync(CrearHabitacion solicitud, int usuario, CancellationToken ct)
    {
        var parametros = new DynamicParameters();
        parametros.Add("IdHabitacion", dbType: DbType.Int32, direction: ParameterDirection.InputOutput);
        parametros.Add("IdEdificio", solicitud.IdEdificio);
        parametros.Add("IdPiso", solicitud.IdPiso);
        parametros.Add("NumeroEnPiso", solicitud.NumeroEnPiso);
        parametros.Add("IdTipoHabitacion", solicitud.IdTipoHabitacion);
        parametros.Add("Estado", solicitud.Estado);
        parametros.Add("Amenidades", JsonSerializer.Serialize(solicitud.Amenidades));
        parametros.Add("IdUsuario", usuario);
        await sp.EjecutarAsync("hab.sp_RegistrarHabitacion", parametros, ct);
        return await ObtenerGestionAsync(parametros.Get<int>("IdHabitacion"), ct);
    }

    public async Task<HabitacionGestionDto> EditarGestionAsync(int id, EditarHabitacion solicitud, int usuario, CancellationToken ct)
    {
        // Reutiliza una transacción del servicio llamante; solo confirma la que este método abrió.
        await using var tx = db.Database.CurrentTransaction is null
            ? await db.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct)
            : null;
        var actual = await sp.ConsultarUnoAsync<Habitacion>("hab.sp_ObtenerHabitacionParaEditar",
            new { IdHabitacion = id, IdUsuario = usuario }, ct) ?? throw NoEncontrada();
        if (!actual.RowVer.SequenceEqual(ServicioHabitaciones.Version(solicitud.RowVersion)))
            throw new ExcepcionNegocio(TipoError.Conflicto, "Otro usuario modificó la habitación. Vuelva a consultarla.");
        if (actual.Estado != solicitud.Estado && (actual.Estado == "OCUPADA" || solicitud.Estado == "OCUPADA"))
            throw new ExcepcionNegocio(TipoError.Conflicto, "La ocupación se administra mediante check-in y check-out.");
        if (actual.IdTipoHabitacion != solicitud.IdTipoHabitacion)
            await CambiarTipoHabitacionAsync(id, solicitud.IdTipoHabitacion, usuario, ct);
        if (actual.Activa != solicitud.Activa)
            await CambiarActivaHabitacionAsync(id, solicitud.Activa, usuario, ct);
        if (actual.Estado != solicitud.Estado)
            await CambiarEstadoHabitacionAsync(id, solicitud.Estado, usuario, ct);
        var anteriores = await db.HabitacionAmenidad.Where(a => a.IdHabitacion == id).Select(a => a.IdAmenidad).ToListAsync(ct);
        foreach (var quitar in anteriores.Except(solicitud.Amenidades))
            await catalogo.ConfigurarAmenidadAsync(quitar, false, null, id, usuario, ct);
        foreach (var agregar in solicitud.Amenidades.Except(anteriores))
        {
            if (!await catalogo.ExisteAmenidadAsync(agregar, true, ct))
                throw new ExcepcionNegocio(TipoError.Validacion, "La amenidad no existe o está inactiva.");
            await catalogo.ConfigurarAmenidadAsync(agregar, true, null, id, usuario, ct);
        }
        await sp.EjecutarAsync("hab.sp_TocarVersionHabitacion", new { IdHabitacion = id, IdUsuario = usuario }, ct);
        var resultado = await ObtenerGestionAsync(id, ct);
        if (tx is not null) await tx.CommitAsync(ct);
        return resultado;
    }

    public async Task<HabitacionGestionDto> AgregarFotoAsync(int id, string version, string archivo, bool principal, int usuario, CancellationToken ct)
    {
        await sp.EjecutarAsync("hab.sp_AdministrarFotoHabitacion", new
        {
            IdHabitacion = id,
            RowVersion = ServicioHabitaciones.Version(version),
            Operacion = "AGREGAR",
            IdUsuario = usuario,
            RutaArchivo = archivo,
            EsPrincipal = principal
        }, ct);
        return await ObtenerGestionAsync(id, ct);
    }

    public async Task<HabitacionGestionDto> CambiarFotoAsync(int id, int foto, string version, bool eliminar, int usuario, CancellationToken ct)
    {
        await sp.EjecutarAsync("hab.sp_AdministrarFotoHabitacion", new
        {
            IdHabitacion = id,
            RowVersion = ServicioHabitaciones.Version(version),
            Operacion = eliminar ? "ELIMINAR" : "PRINCIPAL",
            IdUsuario = usuario,
            IdFoto = foto
        }, ct);
        return await ObtenerGestionAsync(id, ct);
    }

    public async Task<ArchivoFoto> ArchivoAsync(int id, int foto, CancellationToken ct)
    {
        var referencia = await db.HabitacionFoto.AsNoTracking().SingleOrDefaultAsync(f => f.IdHabitacion == id && f.IdFoto == foto, ct)
            ?? throw NoEncontrada();
        var tipo = Path.GetExtension(referencia.RutaArchivo) switch
        {
            ".jpg" => "image/jpeg", ".png" => "image/png", ".webp" => "image/webp",
            _ => throw new ExcepcionNegocio(TipoError.Validacion, "Formato de fotografía inválido.")
        };
        return new(referencia.RutaArchivo, tipo);
    }

    private static TipoHabitacionGestionDto MapearTipo(TipoHabitacion t) => new(
        t.IdTipoHabitacion, t.Nombre, t.CapacidadBase, t.CapacidadMaxima, t.CantidadCamas, t.TipoCama,
        t.PrecioNoche, t.MetrosCuadrados, t.Descripcion, t.Activo,
        t.TipoHabitacionAmenidad.Select(a => new AmenidadGestionDto(a.IdAmenidad, a.IdAmenidadNavigation.Nombre)).ToList());
    private static HabitacionGestionDto Mapear(Habitacion h, List<HabitacionFoto> fotos) => new(
        h.IdHabitacion, h.Codigo, h.IdPisoNavigation.IdEdificio, h.IdPisoNavigation.IdEdificioNavigation.Nombre,
        h.IdPiso, h.IdPisoNavigation.Numero, h.NumeroEnPiso, MapearTipo(h.IdTipoHabitacionNavigation), h.Estado,
        h.Activa, Convert.ToBase64String(h.RowVer),
        h.HabitacionAmenidad.Select(a => new AmenidadGestionDto(a.IdAmenidad, a.IdAmenidadNavigation.Nombre)).ToList(),
        fotos.Where(f => f.IdHabitacion == h.IdHabitacion).Select(f => new FotoDto(f.IdFoto,
            $"/api/habitaciones/{h.IdHabitacion}/fotos/{f.IdFoto}/archivo", f.EsPrincipal, f.OrdenVisualizacion)).ToList());
    private static ExcepcionNegocio NoEncontrada() => new(TipoError.NoEncontrado, "No se encontró la habitación o fotografía solicitada.");
}
