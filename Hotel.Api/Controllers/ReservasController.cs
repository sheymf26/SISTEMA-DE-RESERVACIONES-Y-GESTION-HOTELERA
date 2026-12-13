using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Habitaciones;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;

namespace Hotel.Api.Controllers;

//Búsqueda pública (la app la muestra antes del login)
[ApiController]
[AllowAnonymous]
[Route("api/disponibilidad")]
public sealed class DisponibilidadController(ServicioReservas reservas) : ControllerBase
{
    //?fechaEntrada=2026-12-20&fechaSalida=2026-12-23&personas=2&idTipoHabitacion=2
    [HttpGet]
    public Task<List<DisponibilidadTipo>> Buscar([FromQuery] FiltroDisponibilidad filtro, CancellationToken ct) =>
        reservas.BuscarDisponibilidadAsync(filtro, ct);
}

//Recepción (módulo RESERVAS). Los pagos piden FACTURACION; los reembolsos, además, FACTURACION:A dentro del SP
[ApiController]
[Route("api/reservas")]
public sealed class ReservasController(ServicioReservas reservas) : ControllerBase
{
    //Filtros: ?estado=PENDIENTE&desde=2026-12-01&hasta=2026-12-31&idCliente=5&texto=RES-00&pagina=1&tamano=20
    [HttpGet]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<PaginaReservas> Listar([FromQuery] FiltroReservas filtro, CancellationToken ct) => reservas.ListarAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<ReservaDetalle> Obtener(int id, CancellationToken ct) => reservas.ObtenerAsync(id, ct);

    //Queda PENDIENTE hasta pagar el anticipo (MIN_EXPIRA_PENDIENTE minutos); luego la BD la expira
    [HttpPost]
    [Permiso(Modulos.Reservas, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(SolicitudReserva solicitud, CancellationToken ct)
    {
        var reserva = await reservas.CrearRecepcionAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = reserva.IdReserva }, reserva);
    }

    [HttpPost("{id:int}/descuento")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public Task<ReservaDetalle> AplicarDescuento(int id, SolicitudDescuento solicitud, CancellationToken ct) =>
        reservas.AplicarDescuentoAsync(id, solicitud, ct);

    [HttpPost("{id:int}/pagos")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Crear)]
    public Task<ReservaDetalle> RegistrarPago(int id, SolicitudPago solicitud, CancellationToken ct) =>
        reservas.RegistrarPagoAsync(id, solicitud, ct);

    //Pago registrado por error: no se borra ni se edita, se anula (FACTURACION:A, también exigido en el SP)
    [HttpPost("{id:int}/pagos/{idPago:int}/anulacion")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Anular)]
    public Task<ReservaDetalle> AnularPago(int id, int idPago, SolicitudAnulacionPago solicitud, CancellationToken ct) =>
        reservas.AnularPagoAsync(id, idPago, solicitud, ct);

    //"Vinieron 2 y ahora son 4": recalcula el cargo por persona extra
    [HttpPut("{id:int}/lineas/{idLinea:int}/ocupacion")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public Task<ReservaDetalle> ModificarOcupacion(int id, int idLinea, SolicitudOcupacion solicitud, CancellationToken ct) =>
        reservas.ModificarOcupacionAsync(id, idLinea, solicitud, ct);

    [HttpPost("{id:int}/lineas/{idLinea:int}/cambio")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public Task<ReservaDetalle> CambiarHabitacion(int id, int idLinea, SolicitudCambioHabitacion solicitud, CancellationToken ct) =>
        reservas.CambiarHabitacionAsync(id, idLinea, solicitud, ct);

    [HttpPost("{id:int}/lineas/{idLinea:int}/huespedes")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public async Task<IActionResult> AgregarHuesped(int id, int idLinea, DatosHuesped datos, CancellationToken ct)
    {
        var idHuesped = await reservas.AgregarHuespedAsync(id, idLinea, datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idHuesped });
    }

    [HttpPut("{id:int}/lineas/{idLinea:int}/huespedes/{idHuesped:int}")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public async Task<IActionResult> ActualizarHuesped(int id, int idLinea, int idHuesped, DatosHuesped datos, CancellationToken ct)
    {
        await reservas.ActualizarHuespedAsync(id, idLinea, idHuesped, datos, ct);
        return NoContent();
    }

    //Vista previa: cuánto se retiene y cuánto se reembolsa si se cancela ahora
    [HttpGet("{id:int}/cancelacion")]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<CalculoCancelacion> SimularCancelacion(int id, CancellationToken ct) => reservas.SimularCancelacionAsync(id, ct);

    [HttpPost("{id:int}/cancelacion")]
    [Permiso(Modulos.Reservas, AccionPermiso.Anular)]
    public Task<CalculoCancelacion> Cancelar(int id, SolicitudCancelacion solicitud, CancellationToken ct) =>
        reservas.CancelarAsync(id, solicitud, ct);

    [HttpPost("{id:int}/devolucion-cancelacion")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Anular)]
    public Task<DevolucionCancelacionDto> ProcesarDevolucion(int id, SolicitudProcesoDevolucion solicitud, CancellationToken ct) =>
        reservas.ProcesarDevolucionAsync(id, solicitud, ct);
}

//App de clientes: solo sus propias reservaciones (una ajena responde 404)
[ApiController]
[Authorize(Policy = Politicas.Cliente)]
[Route("api/mis-reservas")]
public sealed class MisReservasController(ServicioReservas reservas) : ControllerBase
{
    [HttpGet]
    public Task<PaginaReservas> Listar([FromQuery] FiltroReservas filtro, CancellationToken ct) => reservas.ListarPropiasAsync(filtro, ct);

    [HttpGet("{id:int}")]
    public Task<ReservaDetalle> Obtener(int id, CancellationToken ct) => reservas.ObtenerPropiaAsync(id, ct);

    [HttpPost]
    public async Task<IActionResult> Crear(SolicitudReserva solicitud, CancellationToken ct)
    {
        var reserva = await reservas.CrearPropiaAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = reserva.IdReserva }, reserva);
    }

    //Solo códigos promocionales y solo si rebajan más que el descuento actual (no son acumulables)
    [HttpPost("{id:int}/descuento")]
    public Task<ReservaDetalle> AplicarCodigo(int id, SolicitudDescuento solicitud, CancellationToken ct) =>
        reservas.AplicarCodigoPropioAsync(id, solicitud.Codigo, ct);

    //Pago con tarjeta (pasarela simulada): con el anticipo cubierto la BD confirma la reservación
    //Mismo límite por IP que el login: evita probar tarjetas en ráfaga
    [HttpPost("{id:int}/pagos")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public Task<ReservaDetalle> Pagar(int id, SolicitudPagoTarjeta solicitud, CancellationToken ct) =>
        reservas.PagarPropiaAsync(id, solicitud, ct);

    [HttpGet("{id:int}/cancelacion")]
    public Task<CalculoCancelacion> SimularCancelacion(int id, CancellationToken ct) => reservas.SimularCancelacionPropiaAsync(id, ct);

    [HttpPost("{id:int}/cancelacion")]
    public Task<CalculoCancelacion> Cancelar(int id, SolicitudCancelacion solicitud, CancellationToken ct) =>
        reservas.CancelarPropiaAsync(id, solicitud, ct);
}

[ApiController]
[Route("api/clientes")]
public sealed class ClientesController(ServicioClientes clientes) : ControllerBase
{
    //Busca por identificación, nombre o correo (máximo 30 resultados)
    [HttpGet]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<List<ClienteDto>> Buscar([FromQuery] string? texto, CancellationToken ct) => clientes.BuscarAsync(texto, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<ClienteDto> Obtener(int id, CancellationToken ct) => clientes.ObtenerAsync(id, ct);

    //Cliente que llega a recepción sin cuenta en la app
    [HttpPost]
    [Permiso(Modulos.Reservas, AccionPermiso.Crear)]
    public async Task<IActionResult> Registrar(DatosPersona persona, CancellationToken ct)
    {
        var idCliente = await clientes.RegistrarAsync(persona, ct);
        return CreatedAtAction(nameof(Obtener), new { id = idCliente }, new { idCliente });
    }

    [HttpPut("{id:int}/contacto")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public async Task<IActionResult> ActualizarContacto(int id, DatosContacto datos, CancellationToken ct)
    {
        await clientes.ActualizarContactoAsync(id, datos, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/descuentos")]
public sealed class DescuentosController(ServicioDescuentos descuentos) : ControllerBase
{
    [HttpGet]
    [Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<List<DescuentoDto>> Listar([FromQuery] bool incluirInactivos, CancellationToken ct) =>
        descuentos.ListarAsync(incluirInactivos, ct);

    [HttpPost]
    [Permiso(Modulos.Reservas, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosDescuento datos, CancellationToken ct)
    {
        var id = await descuentos.CrearAsync(datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idDescuento = id });
    }

    //Si ya se usó en alguna reservación, la BD no deja cambiar sus condiciones (50150): se desactiva y se crea otro
    [HttpPut("{id:int}")]
    [Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosDescuento datos, CancellationToken ct)
    {
        await descuentos.ActualizarAsync(id, datos, ct);
        return NoContent();
    }

    [HttpPatch("{id:int}/estado")]
    [Permiso(Modulos.Reservas, AccionPermiso.Anular)]
    public async Task<IActionResult> CambiarEstado(int id, SolicitudActivo solicitud, CancellationToken ct)
    {
        await descuentos.CambiarEstadoAsync(id, solicitud.Activo, ct);
        return NoContent();
    }
}

//Pública: la app la muestra antes de reservar y antes de cancelar
[ApiController]
[AllowAnonymous]
[Route("api/politicas-cancelacion")]
public sealed class PoliticasCancelacionController(ServicioDescuentos descuentos, ServicioReservas reservas) : ControllerBase
{
    [HttpGet]
    public Task<List<PoliticaCancelacionDto>> Listar(CancellationToken ct) => descuentos.ListarPoliticasAsync(ct);

    [HttpGet("vigente")]
    public Task<PoliticaCancelacionVigente> Vigente(CancellationToken ct) => reservas.PoliticaVigenteAsync(ct);
}
