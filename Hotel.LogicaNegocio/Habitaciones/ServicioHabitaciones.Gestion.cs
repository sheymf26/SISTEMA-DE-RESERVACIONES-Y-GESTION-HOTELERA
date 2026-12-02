using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Habitaciones;

// Extiende el servicio del compañero: conserva estados, tipos, bloqueos y catálogos existentes.
public sealed partial class ServicioHabitaciones
{
    public static readonly string[] Estados = ["DISPONIBLE", "OCUPADA", "LIMPIEZA", "MANTENIMIENTO", "FUERA_SERVICIO"];

    public Task<PaginaHabitaciones> ListarGestionAsync(FiltroGestionHabitaciones filtro, CancellationToken ct)
    {
        if (filtro.Pagina is < 1 or > 10000 || filtro.Tamano is < 1 or > 48 ||
            (filtro.Estado is not null && !Estados.Contains(filtro.Estado)))
            throw new ExcepcionNegocio(TipoError.Validacion, "Filtros o paginación inválidos.");
        return repo.ListarGestionAsync(filtro, ct);
    }

    public Task<HabitacionGestionDto> ObtenerGestionAsync(int id, CancellationToken ct) => repo.ObtenerGestionAsync(id, ct);
    public Task<CatalogosHabitaciones> CatalogosGestionAsync(CancellationToken ct) => repo.CatalogosGestionAsync(ct);
    public Task<HabitacionGestionDto> CrearGestionAsync(CrearHabitacion datos, CancellationToken ct)
    {
        if (!Estados.Contains(datos.Estado) || datos.Estado == "OCUPADA")
            throw new ExcepcionNegocio(TipoError.Validacion, "El estado inicial no es válido; OCUPADA corresponde al check-in.");
        return repo.CrearGestionAsync(datos, IdUsuario, ct);
    }

    public Task<HabitacionGestionDto> EditarGestionAsync(int id, EditarHabitacion datos, CancellationToken ct)
    {
        Version(datos.RowVersion);
        if (!Estados.Contains(datos.Estado)) throw new ExcepcionNegocio(TipoError.Validacion, "Estado inválido.");
        return repo.EditarGestionAsync(id, datos, IdUsuario, ct);
    }

    public Task<HabitacionGestionDto> AgregarFotoAsync(int id, string version, string archivo, bool principal, CancellationToken ct)
    {
        Version(version);
        return repo.AgregarFotoAsync(id, version, archivo, principal, IdUsuario, ct);
    }

    public Task<HabitacionGestionDto> CambiarFotoAsync(int id, int foto, string version, bool eliminar, CancellationToken ct)
    {
        Version(version);
        return repo.CambiarFotoAsync(id, foto, version, eliminar, IdUsuario, ct);
    }

    public Task<ArchivoFoto> ArchivoAsync(int id, int foto, CancellationToken ct) => repo.ArchivoAsync(id, foto, ct);

    public static byte[] Version(string version)
    {
        try
        {
            var bytes = Convert.FromBase64String(version);
            if (bytes.Length == 8) return bytes;
        }
        catch (FormatException) { }
        throw new ExcepcionNegocio(TipoError.Validacion, "La versión del registro no es válida. Vuelva a consultarlo.");
    }
}
