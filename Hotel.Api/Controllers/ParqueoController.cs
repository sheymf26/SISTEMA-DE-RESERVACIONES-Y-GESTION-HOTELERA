using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Parqueo;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo PARQUEO. Los SP vuelven a exigir el permiso: V consultar, C registrar vehículo e incidentes,
//E salida y cambio de espacio, A crear y configurar espacios (administración). Sin cobros: va en la tarifa
[ApiController]
[Route("api/parqueo")]
public sealed class ParqueoController(ServicioParqueo parqueo) : ControllerBase
{
    //Espacios disponibles, ocupados, total y vehículos estacionados
    [HttpGet("panel")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Ver)]
    public Task<PanelParqueo> Panel(CancellationToken ct) => parqueo.PanelAsync(ct);

    //Espacio | Placa | Huésped | Habitación | Entrada | Estado. ?soloDisponibles=true para asignar
    [HttpGet("espacios")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Ver)]
    public Task<List<EspacioParqueoDto>> Espacios([FromQuery] FiltroEspaciosParqueo filtro, CancellationToken ct) =>
        parqueo.ListarEspaciosAsync(filtro, ct);

    [HttpPost("espacios")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Anular)]
    public async Task<IActionResult> CrearEspacio(DatosEspacioParqueo datos, CancellationToken ct) =>
        StatusCode(StatusCodes.Status201Created, await parqueo.GuardarEspacioAsync(null, datos, ct));

    [HttpPut("espacios/{id:int}")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Anular)]
    public Task<EspacioParqueoDto> ActualizarEspacio(int id, DatosEspacioParqueo datos, CancellationToken ct) =>
        parqueo.GuardarEspacioAsync(id, datos, ct);

    //Registrar vehículo y asignar espacio (la entrada la fecha la BD; no admite un espacio ocupado)
    [HttpPost("estancias")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Crear)]
    public async Task<IActionResult> RegistrarEntrada(SolicitudEntradaParqueo solicitud, CancellationToken ct) =>
        StatusCode(StatusCodes.Status201Created, await parqueo.RegistrarEntradaAsync(solicitud, ct));

    [HttpPost("estancias/{id:int}/salida")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Editar)]
    public async Task<IActionResult> RegistrarSalida(int id, SolicitudSalidaParqueo solicitud, CancellationToken ct)
    {
        await parqueo.RegistrarSalidaAsync(id, solicitud, ct);
        return NoContent();
    }

    //Asignar otro espacio al vehículo que ya está dentro
    [HttpPut("estancias/{id:int}/espacio")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Editar)]
    public Task<EspacioParqueoDto> Reasignar(int id, SolicitudReasignarEspacio solicitud, CancellationToken ct) =>
        parqueo.ReasignarEspacioAsync(id, solicitud, ct);

    [HttpGet("historial")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<EstanciaParqueoDto>> Historial([FromQuery] FiltroHistorialParqueo filtro, CancellationToken ct) =>
        parqueo.HistorialAsync(filtro, ct);

    [HttpPost("incidentes")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Crear)]
    public async Task<IActionResult> ReportarIncidente(SolicitudIncidenteParqueo solicitud, CancellationToken ct) =>
        StatusCode(StatusCodes.Status201Created, new { idIncidente = await parqueo.ReportarIncidenteAsync(solicitud, ct) });

    [HttpGet("incidentes")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<IncidenteParqueoDto>> Incidentes([FromQuery] FiltroIncidentesParqueo filtro, CancellationToken ct) =>
        parqueo.IncidentesAsync(filtro, ct);

    //Huésped o reservación asociada: confirmadas o en estadía (?texto=RES-0000012, nombre o habitación)
    [HttpGet("reservas")]
    [Permiso(Modulos.Parqueo, AccionPermiso.Ver)]
    public Task<List<ReservaParqueoDto>> Reservas([FromQuery] string? texto, CancellationToken ct) =>
        parqueo.BuscarReservasAsync(texto, ct);
}
