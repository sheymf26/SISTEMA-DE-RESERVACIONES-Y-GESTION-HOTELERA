using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

[ApiController]
[Route("api/edificios")]
public sealed class EdificiosController(ServicioHabitaciones habitaciones) : ControllerBase
{
    //Estructura fija (máx. 4 edificios × 6 pisos × 10 habitaciones): solo lectura
    [HttpGet]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<EdificioDto>> Listar(CancellationToken ct) => habitaciones.ListarEdificiosAsync(ct);
}

[ApiController]
[Route("api/habitaciones")]
public sealed partial class HabitacionesController(ServicioHabitaciones habitaciones, Hotel.Api.Habitaciones.AlmacenFotos fotos) : ControllerBase
{
    //Filtros opcionales: ?edificio=A&piso=3&idTipoHabitacion=2&estado=LIMPIEZA&activa=true
    [HttpGet]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<HabitacionResumen>> Listar([FromQuery] FiltroHabitaciones filtro, CancellationToken ct) =>
        habitaciones.ListarAsync(filtro, ct);

    //Panel de ocupación del día por edificio (hab.vw_OcupacionHoy)
    [HttpGet("ocupacion")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<OcupacionEdificio>> Ocupacion(CancellationToken ct) => habitaciones.ObtenerOcupacionAsync(ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<HabitacionDetalle> Obtener(int id, CancellationToken ct) => habitaciones.ObtenerAsync(id, ct);

    //DISPONIBLE / LIMPIEZA / MANTENIMIENTO / FUERA_SERVICIO (OCUPADA solo la pone el check-in)
    [HttpPut("{id:int}/estado")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> CambiarEstado(int id, SolicitudEstadoHabitacion solicitud, CancellationToken ct)
    {
        await habitaciones.CambiarEstadoAsync(id, solicitud.Estado, ct);
        return NoContent();
    }

    [HttpPut("{id:int}/tipo")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> CambiarTipo(int id, SolicitudTipoDeHabitacion solicitud, CancellationToken ct)
    {
        await habitaciones.CambiarTipoAsync(id, solicitud.IdTipoHabitacion, ct);
        return NoContent();
    }

    [HttpPatch("{id:int}/activa")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Anular)]
    public async Task<IActionResult> CambiarActiva(int id, SolicitudActivo solicitud, CancellationToken ct)
    {
        await habitaciones.CambiarActivaAsync(id, solicitud.Activo, ct);
        return NoContent();
    }

    //Amenidades extra de esta habitación (además de las de su tipo)
    [HttpPut("{id:int}/amenidades/{idAmenidad:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> AsignarAmenidad(int id, int idAmenidad, CancellationToken ct)
    {
        await habitaciones.ConfigurarAmenidadAsync(id, idAmenidad, asignar: true, ct);
        return NoContent();
    }

    [HttpDelete("{id:int}/amenidades/{idAmenidad:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> QuitarAmenidad(int id, int idAmenidad, CancellationToken ct)
    {
        await habitaciones.ConfigurarAmenidadAsync(id, idAmenidad, asignar: false, ct);
        return NoContent();
    }

    //Bloqueos por mantenimiento

    //Por defecto solo los vigentes; ?todos=true incluye vencidos y anulados
    [HttpGet("{id:int}/bloqueos")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Ver)]
    public Task<List<BloqueoDto>> Bloqueos(int id, [FromQuery] bool todos, CancellationToken ct) =>
        habitaciones.ListarBloqueosAsync(id, soloVigentes: !todos, ct);

    [HttpPost("{id:int}/bloqueos")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> CrearBloqueo(int id, SolicitudBloqueo solicitud, CancellationToken ct)
    {
        var idBloqueo = await habitaciones.CrearBloqueoAsync(id, solicitud, ct);
        return StatusCode(StatusCodes.Status201Created, new { idBloqueo });
    }

    //Anulación lógica (Activo = 0): el bloqueo queda en el historial
    [HttpDelete("{id:int}/bloqueos/{idBloqueo:int}")]
    [Permiso(Modulos.Habitaciones, AccionPermiso.Editar)]
    public async Task<IActionResult> AnularBloqueo(int id, int idBloqueo, CancellationToken ct)
    {
        await habitaciones.AnularBloqueoAsync(id, idBloqueo, ct);
        return NoContent();
    }
}
