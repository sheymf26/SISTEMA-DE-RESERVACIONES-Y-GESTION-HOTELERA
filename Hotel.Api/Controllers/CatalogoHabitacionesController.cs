using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Catálogo público para la app de clientes (sin sesión)
[ApiController]
[AllowAnonymous]
[Route("api/catalogo")]
public sealed class CatalogoController(ServicioCatalogoHabitaciones catalogo) : ControllerBase
{
    [HttpGet("tipos-habitacion")]
    public Task<List<TipoHabitacionPublico>> TiposHabitacion(CancellationToken ct) => catalogo.ListarTiposPublicosAsync(ct);
}

[ApiController]
[Route("api/tipos-habitacion")]
public sealed class TiposHabitacionController(ServicioCatalogoHabitaciones catalogo) : ControllerBase
{
    [HttpGet]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<TipoHabitacionDto>> Listar([FromQuery] bool incluirInactivos, CancellationToken ct) =>
        catalogo.ListarTiposAsync(incluirInactivos, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<TipoHabitacionDto> Obtener(int id, CancellationToken ct) => catalogo.ObtenerTipoAsync(id, ct);

    [HttpPost]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosTipoHabitacion datos, CancellationToken ct)
    {
        var id = await catalogo.CrearTipoAsync(datos, ct);
        return CreatedAtAction(nameof(Obtener), new { id }, new { idTipoHabitacion = id });
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosTipoHabitacion datos, CancellationToken ct)
    {
        await catalogo.ActualizarTipoAsync(id, datos, ct);
        return NoContent();
    }

    [HttpPatch("{id:int}/estado")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Anular)]
    public async Task<IActionResult> CambiarEstado(int id, SolicitudActivo solicitud, CancellationToken ct)
    {
        await catalogo.CambiarEstadoTipoAsync(id, solicitud.Activo, ct);
        return NoContent();
    }

    //Amenidad para todas las habitaciones del tipo
    [HttpPut("{id:int}/amenidades/{idAmenidad:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> AsignarAmenidad(int id, int idAmenidad, CancellationToken ct)
    {
        await catalogo.ConfigurarAmenidadTipoAsync(id, idAmenidad, asignar: true, ct);
        return NoContent();
    }

    [HttpDelete("{id:int}/amenidades/{idAmenidad:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> QuitarAmenidad(int id, int idAmenidad, CancellationToken ct)
    {
        await catalogo.ConfigurarAmenidadTipoAsync(id, idAmenidad, asignar: false, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/amenidades")]
public sealed class AmenidadesController(ServicioCatalogoHabitaciones catalogo) : ControllerBase
{
    [HttpGet]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<AmenidadDto>> Listar(CancellationToken ct) => catalogo.ListarAmenidadesAsync(ct);

    [HttpPost]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosAmenidad datos, CancellationToken ct)
    {
        var id = await catalogo.CrearAmenidadAsync(datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idAmenidad = id });
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosAmenidad datos, CancellationToken ct)
    {
        await catalogo.ActualizarAmenidadAsync(id, datos, ct);
        return NoContent();
    }

    [HttpPatch("{id:int}/estado")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Anular)]
    public async Task<IActionResult> CambiarEstado(int id, SolicitudActivo solicitud, CancellationToken ct)
    {
        await catalogo.CambiarEstadoAmenidadAsync(id, solicitud.Activo, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/temporadas")]
public sealed class TemporadasController(ServicioCatalogoHabitaciones catalogo) : ControllerBase
{
    //?anio=2027 devuelve las temporadas que tocan ese año
    [HttpGet]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<TemporadaDto>> Listar([FromQuery] int? anio, CancellationToken ct) => catalogo.ListarTemporadasAsync(anio, ct);

    [HttpPost]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosTemporada datos, CancellationToken ct)
    {
        var id = await catalogo.CrearTemporadaAsync(datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idTemporada = id });
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosTemporada datos, CancellationToken ct)
    {
        await catalogo.ActualizarTemporadaAsync(id, datos, ct);
        return NoContent();
    }

    [HttpPatch("{id:int}/estado")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Anular)]
    public async Task<IActionResult> CambiarEstado(int id, SolicitudActivo solicitud, CancellationToken ct)
    {
        await catalogo.CambiarEstadoTemporadaAsync(id, solicitud.Activo, ct);
        return NoContent();
    }
}
