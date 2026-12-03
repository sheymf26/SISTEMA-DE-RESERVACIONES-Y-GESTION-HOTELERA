using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Planilla;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo PLANILLA. Permisos: V consultar, C crear y registrar horas, E editar/aprobar horas/ajustar/pagar, A aprobar y anular planillas

[ApiController]
[Route("api/puestos")]
public sealed class PuestosController(ServicioPlanilla planilla) : ControllerBase
{
    [HttpGet]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<List<PuestoDto>> Listar([FromQuery] bool incluirInactivos, CancellationToken ct) =>
        planilla.ListarPuestosAsync(incluirInactivos, ct);

    [HttpPost]
    [Permiso(Modulos.Planilla, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosPuesto datos, CancellationToken ct)
    {
        var id = await planilla.CrearPuestoAsync(datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idPuesto = id });
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosPuesto datos, CancellationToken ct)
    {
        await planilla.ActualizarPuestoAsync(id, datos, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/empleados")]
public sealed class EmpleadosController(ServicioPlanilla planilla) : ControllerBase
{
    //?texto=rojas&idPuesto=2&activo=true&pagina=1&tamano=20
    [HttpGet]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<PaginaEmpleados> Listar([FromQuery] FiltroEmpleados filtro, CancellationToken ct) => planilla.ListarEmpleadosAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<EmpleadoDto> Obtener(int id, CancellationToken ct) => planilla.ObtenerEmpleadoAsync(id, ct);

    [HttpPost]
    [Permiso(Modulos.Planilla, AccionPermiso.Crear)]
    public async Task<IActionResult> Registrar(SolicitudEmpleado solicitud, CancellationToken ct)
    {
        var empleado = await planilla.RegistrarEmpleadoAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = empleado.IdEmpleado }, empleado);
    }

    [HttpPut("{id:int}/laboral")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public Task<EmpleadoDto> ActualizarLaboral(int id, DatosLaborales datos, CancellationToken ct) =>
        planilla.ActualizarDatosLaboralesAsync(id, datos, ct);

    [HttpPut("{id:int}/contacto")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public Task<EmpleadoDto> ActualizarContacto(int id, DatosContacto datos, CancellationToken ct) =>
        planilla.ActualizarContactoAsync(id, datos, ct);

    //Quita sus roles del sistema y cierra sus sesiones
    [HttpPost("{id:int}/baja")]
    [Permiso(Modulos.Planilla, AccionPermiso.Anular)]
    public async Task<IActionResult> DarDeBaja(int id, SolicitudBajaEmpleado solicitud, CancellationToken ct)
    {
        await planilla.DarDeBajaAsync(id, solicitud, ct);
        return NoContent();
    }

    [HttpPost("{id:int}/reactivacion")]
    [Permiso(Modulos.Planilla, AccionPermiso.Anular)]
    public async Task<IActionResult> Reactivar(int id, CancellationToken ct)
    {
        await planilla.ReactivarAsync(id, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/registro-horas")]
public sealed class RegistroHorasController(ServicioPlanilla planilla) : ControllerBase
{
    //?idEmpleado=5&desde=2026-12-01&hasta=2026-12-15&aprobado=false
    [HttpGet]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<List<RegistroHorasDto>> Listar([FromQuery] FiltroHoras filtro, CancellationToken ct) => planilla.ListarHorasAsync(filtro, ct);

    //Crea o reemplaza las horas de un empleado en un día
    [HttpPut]
    [Permiso(Modulos.Planilla, AccionPermiso.Crear)]
    public async Task<IActionResult> Guardar(SolicitudHoras solicitud, CancellationToken ct)
    {
        var id = await planilla.GuardarHorasAsync(solicitud, ct);
        return Ok(new { idRegistro = id });
    }

    [HttpPost("aprobacion")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public async Task<IActionResult> Aprobar(SolicitudAprobarHoras solicitud, CancellationToken ct)
    {
        var aprobados = await planilla.AprobarHorasAsync(solicitud, ct);
        return Ok(new { aprobados });
    }
}

[ApiController]
[Route("api/planillas")]
public sealed class PlanillasController(ServicioPlanilla planilla) : ControllerBase
{
    //?estado=BORRADOR&anio=2026
    [HttpGet]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<List<PlanillaResumen>> Listar([FromQuery] FiltroPlanillas filtro, CancellationToken ct) => planilla.ListarPlanillasAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Planilla, AccionPermiso.Ver)]
    public Task<PlanillaDto> Obtener(int id, CancellationToken ct) => planilla.ObtenerPlanillaAsync(id, ct);

    //Calcula salario, horas extra aprobadas y CCSS de todos los empleados activos del periodo
    [HttpPost]
    [Permiso(Modulos.Planilla, AccionPermiso.Crear)]
    public async Task<IActionResult> Generar(SolicitudPlanilla solicitud, CancellationToken ct)
    {
        var generada = await planilla.GenerarPlanillaAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = generada.Resumen.IdPlanilla }, generada);
    }

    //Bonificaciones, impuesto sobre la renta y otras deducciones (solo en BORRADOR)
    [HttpPut("{id:int}/lineas/{idLinea:int}")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public Task<PlanillaDto> AjustarLinea(int id, int idLinea, AjusteLineaPlanilla ajuste, CancellationToken ct) =>
        planilla.AjustarLineaAsync(id, idLinea, ajuste, ct);

    //Debe aprobarla alguien distinto de quien la generó
    [HttpPost("{id:int}/aprobacion")]
    [Permiso(Modulos.Planilla, AccionPermiso.Anular)]
    public Task<PlanillaDto> Aprobar(int id, CancellationToken ct) => planilla.AprobarAsync(id, ct);

    [HttpPost("{id:int}/pago")]
    [Permiso(Modulos.Planilla, AccionPermiso.Editar)]
    public Task<PlanillaDto> Pagar(int id, CancellationToken ct) => planilla.PagarAsync(id, ct);

    [HttpPost("{id:int}/anulacion")]
    [Permiso(Modulos.Planilla, AccionPermiso.Anular)]
    public Task<PlanillaDto> Anular(int id, CancellationToken ct) => planilla.AnularAsync(id, ct);
}
