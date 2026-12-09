using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo LIMPIEZA (camarista). El check-out deja la habitación pendiente; al finalizar queda DISPONIBLE salvo daños abiertos
[ApiController]
[Route("api/limpieza")]
public sealed class LimpiezaController(ServicioLimpieza limpieza) : ControllerBase
{
    [HttpGet("panel")]
    [Permiso(Modulos.Limpieza, AccionPermiso.Ver)]
    public Task<PanelLimpieza> Panel(CancellationToken ct) => limpieza.PanelAsync(ct);

    //Habitación | Piso | Estado de limpieza | Empleado. ?estado=PENDIENTE|EN_LIMPIEZA|LIMPIA|MANTENIMIENTO&idEdificio=
    [HttpGet("habitaciones")]
    [Permiso(Modulos.Limpieza, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<LimpiezaHabitacionDto>> Habitaciones([FromQuery] FiltroLimpieza filtro, CancellationToken ct) =>
        limpieza.ListarAsync(filtro, ct);

    [HttpPost("habitaciones/{id:int}/inicio")]
    [Permiso(Modulos.Limpieza, AccionPermiso.Editar)]
    public async Task<IActionResult> Iniciar(int id, CancellationToken ct)
    {
        await limpieza.IniciarAsync(id, ct);
        return NoContent();
    }

    [HttpPost("habitaciones/{id:int}/fin")]
    [Permiso(Modulos.Limpieza, AccionPermiso.Editar)]
    public Task<EstadoHabitacionDto> Finalizar(int id, SolicitudFinLimpieza solicitud, CancellationToken ct) =>
        limpieza.FinalizarAsync(id, solicitud, ct);

    [HttpGet("habitaciones/{id:int}/historial")]
    [Permiso(Modulos.Limpieza, AccionPermiso.Ver)]
    public Task<List<RegistroLimpiezaDto>> Historial(int id, CancellationToken ct) => limpieza.HistorialAsync(id, ct);
}

//Módulo MANTENIMIENTO. C reportar (camarista, recepción), E atender, A cancelar solicitudes y autorizar de nuevo una habitación
[ApiController]
[Route("api/mantenimiento")]
public sealed class MantenimientoController(ServicioMantenimiento mantenimiento) : ControllerBase
{
    [HttpGet("panel")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Ver)]
    public Task<PanelMantenimiento> Panel(CancellationToken ct) => mantenimiento.PanelAsync(ct);

    //Solicitud | Ubicación | Problema | Prioridad | Estado. ?estado=PENDIENTE,EN_PROCESO&prioridad=&idHabitacion=&soloAsignadasAMi=
    [HttpGet("solicitudes")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<SolicitudMantenimientoDto>> Solicitudes([FromQuery] FiltroMantenimiento filtro, CancellationToken ct) =>
        mantenimiento.ListarAsync(filtro, ct);

    [HttpGet("solicitudes/{id:int}")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Ver)]
    public Task<DetalleSolicitudMantenimiento> Obtener(int id, CancellationToken ct) => mantenimiento.ObtenerAsync(id, ct);

    //Reportar un daño (habitación o ubicación). fueraDeServicio = true la saca de las reservaciones
    [HttpPost("solicitudes")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Crear)]
    public async Task<IActionResult> Reportar(SolicitudReporteMantenimiento solicitud, CancellationToken ct)
    {
        var detalle = await mantenimiento.ReportarAsync(solicitud, null, ct);
        return CreatedAtAction(nameof(Obtener), new { id = detalle.Solicitud.IdSolicitud }, detalle);
    }

    //Problema adicional encontrado al atender otra solicitud (sin lugar indicado, usa el de la original)
    [HttpPost("solicitudes/{id:int}/adicional")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Crear)]
    public async Task<IActionResult> ReportarAdicional(int id, SolicitudReporteMantenimiento solicitud, CancellationToken ct)
    {
        var detalle = await mantenimiento.ReportarAsync(solicitud, id, ct);
        return CreatedAtAction(nameof(Obtener), new { id = detalle.Solicitud.IdSolicitud }, detalle);
    }

    [HttpPut("solicitudes/{id:int}/tecnico")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Editar)]
    public Task<DetalleSolicitudMantenimiento> AsignarTecnico(int id, SolicitudTecnico solicitud, CancellationToken ct) =>
        mantenimiento.AsignarTecnicoAsync(id, solicitud, ct);

    [HttpPost("solicitudes/{id:int}/inicio")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Editar)]
    public Task<DetalleSolicitudMantenimiento> Iniciar(int id, CancellationToken ct) => mantenimiento.IniciarAsync(id, ct);

    [HttpPost("solicitudes/{id:int}/observaciones")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Editar)]
    public Task<DetalleSolicitudMantenimiento> Observacion(int id, SolicitudTexto solicitud, CancellationToken ct) =>
        mantenimiento.RegistrarNotaAsync(id, solicitud, ct);

    //Texto = trabajo realizado
    [HttpPost("solicitudes/{id:int}/fin")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Editar)]
    public Task<DetalleSolicitudMantenimiento> Finalizar(int id, SolicitudTexto solicitud, CancellationToken ct) =>
        mantenimiento.FinalizarAsync(id, solicitud, ct);

    //Texto = motivo
    [HttpPost("solicitudes/{id:int}/cancelacion")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Anular)]
    public Task<DetalleSolicitudMantenimiento> Cancelar(int id, SolicitudTexto solicitud, CancellationToken ct) =>
        mantenimiento.CancelarAsync(id, solicitud, ct);

    //Autoriza de nuevo una habitación fuera de servicio o en mantenimiento (sin solicitudes abiertas)
    [HttpPost("habitaciones/{id:int}/autorizacion")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Anular)]
    public async Task<IActionResult> Autorizar(int id, CancellationToken ct)
    {
        await mantenimiento.AutorizarDisponibilidadAsync(id, ct);
        return NoContent();
    }

    [HttpGet("tecnicos")]
    [Permiso(Modulos.Mantenimiento, AccionPermiso.Ver)]
    public Task<List<TecnicoMantenimientoDto>> Tecnicos(CancellationToken ct) => mantenimiento.ListarTecnicosAsync(ct);
}
