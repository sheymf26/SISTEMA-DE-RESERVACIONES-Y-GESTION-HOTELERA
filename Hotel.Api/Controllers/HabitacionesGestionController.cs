using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

// Rutas adicionales del mismo controlador; los contratos publicados por el compañero se conservan.
public sealed partial class HabitacionesController
{
    [HttpGet("pagina")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<PaginaHabitaciones> Pagina([FromQuery] FiltroGestionHabitaciones filtro, CancellationToken ct)
        => habitaciones.ListarGestionAsync(filtro, ct);

    [HttpGet("catalogos")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<CatalogosHabitaciones> Catalogos(CancellationToken ct) => habitaciones.CatalogosGestionAsync(ct);

    [HttpGet("{id:int}/gestion")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<HabitacionGestionDto> Gestion(int id, CancellationToken ct) => habitaciones.ObtenerGestionAsync(id, ct);

    [HttpPost]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Crear)]
    public async Task<ActionResult<HabitacionGestionDto>> Crear(CrearHabitacion datos, CancellationToken ct)
    {
        var resultado = await habitaciones.CrearGestionAsync(datos, ct);
        return CreatedAtAction(nameof(Gestion), new { id = resultado.IdHabitacion }, resultado);
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public Task<HabitacionGestionDto> Editar(int id, EditarHabitacion datos, CancellationToken ct)
        => habitaciones.EditarGestionAsync(id, datos, ct);

    [HttpPost("{id:int}/fotos")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    [RequestSizeLimit(6 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 6 * 1024 * 1024)]
    public async Task<HabitacionGestionDto> AgregarFoto(int id, [FromForm] IFormFile archivo,
        [FromForm] string rowVersion, [FromForm] bool esPrincipal, CancellationToken ct)
    {
        ServicioHabitaciones.Version(rowVersion);
        var actual = await habitaciones.ObtenerGestionAsync(id, ct);
        if (actual.RowVersion != rowVersion)
            throw new Hotel.LogicaNegocio.Errores.ExcepcionNegocio(Hotel.LogicaNegocio.Errores.TipoError.Conflicto, "La habitación cambió. Vuelva a consultarla.");
        var referencia = await fotos.GuardarAsync(archivo, ct);
        return await habitaciones.AgregarFotoAsync(id, rowVersion, referencia, esPrincipal, ct);
    }

    [HttpPut("{id:int}/fotos/{foto:int}/principal")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public Task<HabitacionGestionDto> Principal(int id, int foto, VersionHabitacion datos, CancellationToken ct)
        => habitaciones.CambiarFotoAsync(id, foto, datos.RowVersion, false, ct);

    [HttpDelete("{id:int}/fotos/{foto:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public Task<HabitacionGestionDto> EliminarFoto(int id, int foto, [FromBody] VersionHabitacion datos, CancellationToken ct)
        => habitaciones.CambiarFotoAsync(id, foto, datos.RowVersion, true, ct);

    [HttpGet("{id:int}/fotos/{foto:int}/archivo")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public async Task<IActionResult> Archivo(int id, int foto, CancellationToken ct)
    {
        var referencia = await habitaciones.ArchivoAsync(id, foto, ct);
        var ruta = fotos.Ruta(referencia.RutaArchivo);
        if (!System.IO.File.Exists(ruta)) return NotFound();
        Response.Headers.CacheControl = "private, no-store";
        Response.Headers.XContentTypeOptions = "nosniff";
        return PhysicalFile(ruta, referencia.TipoContenido);
    }
}
