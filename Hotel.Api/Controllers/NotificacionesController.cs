using Hotel.LogicaNegocio.Notificaciones;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.ComponentModel.DataAnnotations;

namespace Hotel.Api.Controllers;

// Nunca acepta IdUsuario o roles del cliente: la identidad se obtiene del JWT validado.
[ApiController, Authorize(Policy = "CentroNotificaciones"), Route("api/notificaciones")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class NotificacionesController(ServicioNotificaciones servicio) : ControllerBase
{
    [HttpGet] public Task<List<NotificacionDto>> Listar([FromQuery] FiltroNotificaciones filtro, CancellationToken ct) => servicio.ListarAsync(filtro, ct);
    [HttpGet("resumen")] public Task<ResumenNotificaciones> Resumen(CancellationToken ct) => servicio.ResumenAsync(ct);
    [HttpGet("flujo")] public Task Flujo([FromServices] Hotel.Api.Notificaciones.EntregaNotificaciones entrega) => entrega.EjecutarAsync(HttpContext);
    [HttpGet("estado")] public Task<EstadoEntregaNotificaciones> Estado(CancellationToken ct) => servicio.EstadoEntregaAsync(ct);
    [HttpGet("calendario")] public Task<List<DiaNotificaciones>> Calendario([FromQuery, Required] DateOnly? mes, CancellationToken ct) => servicio.CalendarioAsync(mes!.Value, ct);
    [HttpPut("{id:long}/lectura")] public Task Leer([Range(1, long.MaxValue)] long id, CancellationToken ct) => servicio.LeerAsync(id, null, ct);
    [HttpPut("lectura")] public Task LeerTodas(SolicitudLectura solicitud, CancellationToken ct) => servicio.LeerAsync(null, solicitud.Hasta, ct);
    [HttpPost("recordatorios")] public Task<long> Crear(SolicitudRecordatorio solicitud, CancellationToken ct) => servicio.CrearRecordatorioAsync(solicitud, ct);
    [HttpPut("recordatorios/{id:long}/cancelacion")] public Task Cancelar([Range(1, long.MaxValue)] long id, CancellationToken ct) => servicio.CancelarRecordatorioAsync(id, ct);
}
