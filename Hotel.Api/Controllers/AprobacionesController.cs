using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Aprobaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo APROBACIONES. Aprobar y rechazar: APROBACIONES:E y además ser el Jefe General (lo valida la BD).
//Cada decisión guarda quién, fecha, hora y motivo; una solicitud no se ejecuta dos veces
[ApiController]
[Route("api/aprobaciones")]
public sealed class AprobacionesController(ServicioAprobaciones aprobaciones) : ControllerBase
{
    //Pendientes, aprobadas, rechazadas
    [HttpGet("panel")]
    [Permiso(Modulos.Aprobaciones, AccionPermiso.Ver)]
    public Task<PanelAprobaciones> Panel(CancellationToken ct) => aprobaciones.PanelAsync(ct);

    //Solicitud | Empleado | Tipo | Fecha | Estado (historial completo con filtros)
    [HttpGet("solicitudes")]
    [Permiso(Modulos.Aprobaciones, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<SolicitudAprobacionDto>> Solicitudes([FromQuery] FiltroSolicitudes filtro, CancellationToken ct) =>
        aprobaciones.ListarAsync(filtro, false, ct);

    //Cualquier empleado: las solicitudes que él hizo (p. ej. tras un 409 "Aprobación requerida")
    [HttpGet("mias")]
    public Task<ResultadoPaginado<SolicitudAprobacionDto>> Mias([FromQuery] FiltroSolicitudes filtro, CancellationToken ct) =>
        aprobaciones.ListarAsync(filtro, true, ct);

    //Detalle con los datos de la operación. Lo ve APROBACIONES:V o quien la pidió
    [HttpGet("solicitudes/{id:int}")]
    public Task<SolicitudAprobacionDto> Obtener(int id, CancellationToken ct) => aprobaciones.ObtenerAsync(id, ct);

    [HttpPost("solicitudes/{id:int}/aprobacion")]
    [Permiso(Modulos.Aprobaciones, AccionPermiso.Editar)]
    public Task<SolicitudAprobacionDto> Aprobar(int id, SolicitudResolucion solicitud, CancellationToken ct) =>
        aprobaciones.ResolverAsync(id, true, solicitud, ct);

    [HttpPost("solicitudes/{id:int}/rechazo")]
    [Permiso(Modulos.Aprobaciones, AccionPermiso.Editar)]
    public Task<SolicitudAprobacionDto> Rechazar(int id, SolicitudResolucion solicitud, CancellationToken ct) =>
        aprobaciones.ResolverAsync(id, false, solicitud, ct);

    //Quien la pidió la retira mientras siga pendiente
    [HttpPost("solicitudes/{id:int}/cancelacion")]
    public Task<SolicitudAprobacionDto> Retirar(int id, SolicitudRetiro solicitud, CancellationToken ct) =>
        aprobaciones.CancelarAsync(id, solicitud, ct);

    //Otras excepciones administrativas: solo se registra la decisión del Jefe General
    [HttpPost("excepciones")]
    [Permiso(Modulos.Aprobaciones, AccionPermiso.Crear)]
    public async Task<IActionResult> Excepcion(SolicitudExcepcion solicitud, CancellationToken ct) =>
        Respuesta(await aprobaciones.SolicitarExcepcionAsync(solicitud, ct));

    //202: quedó pendiente del Jefe General. 200: la registró el Jefe General y ya se aplicó
    internal static IActionResult Respuesta(SolicitudAprobacionDto s) =>
        new ObjectResult(s) { StatusCode = s.Estado == "PENDIENTE" ? StatusCodes.Status202Accepted : StatusCodes.Status200OK };
}

//Operaciones de reservaciones que siempre pasan por el Jefe General
[ApiController]
[Route("api/reservas")]
public sealed class ExcepcionesReservaController(ServicioAprobaciones aprobaciones) : ControllerBase
{
    //Descuento a la medida (fuera del catálogo); los del catálogo se siguen aplicando en /api/reservas/{id}/descuento
    [HttpPost("{id:int}/descuento-extraordinario")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public async Task<IActionResult> Descuento(int id, SolicitudDescuentoExtraordinario solicitud, CancellationToken ct) =>
        AprobacionesController.Respuesta(await aprobaciones.SolicitarDescuentoAsync(id, solicitud, ct));

    //Cancelar con una penalización menor a la de la política
    [HttpPost("{id:int}/cancelacion-excepcional")]
    [Permiso(Modulos.Reservas, AccionPermiso.Anular)]
    public async Task<IActionResult> Cancelacion(int id, SolicitudCancelacionExcepcional solicitud, CancellationToken ct) =>
        AprobacionesController.Respuesta(await aprobaciones.SolicitarCancelacionAsync(id, solicitud, ct));

    //Devolver más que el saldo a favor del cliente (o en una reservación cancelada / no presentada)
    [HttpPost("{id:int}/devolucion-excepcional")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Anular)]
    public async Task<IActionResult> Devolucion(int id, SolicitudDevolucionExcepcional solicitud, CancellationToken ct) =>
        AprobacionesController.Respuesta(await aprobaciones.SolicitarDevolucionAsync(id, solicitud, ct));
}
