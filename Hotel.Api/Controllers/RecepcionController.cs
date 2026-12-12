using System.Security.Cryptography;
using System.Text;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Recepcion;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo RECEPCION. Los SP vuelven a exigir el permiso (RECEPCION:E check-in/out y revocar, RECEPCION:C emitir)
[ApiController]
[Route("api/recepcion")]
public sealed class RecepcionController(ServicioRecepcion recepcion) : ControllerBase
{
    //Llegadas, salidas y hospedados de un día: ?fecha=2026-12-20 (por defecto hoy)
    [HttpGet("panel")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Ver)]
    public Task<PanelRecepcion> Panel([FromQuery] FiltroPanelRecepcion filtro, CancellationToken ct) =>
        recepcion.ObtenerPanelAsync(filtro, ct);

    //Solo reservaciones CONFIRMADAS, dentro de sus fechas y con las habitaciones DISPONIBLES (listas)
    [HttpPost("reservas/{id:int}/checkin")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Editar)]
    public Task<ReservaDetalle> CheckIn(int id, CancellationToken ct) => recepcion.CheckInAsync(id, ct);
    [HttpPost("reservas/{id:int}/no-show")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Editar), Permiso(Modulos.Reservas, AccionPermiso.Anular)]
    public Task<ReservaDetalle> NoShow(int id, SolicitudNoShow s, CancellationToken ct) => recepcion.NoShowAsync(id, s, ct);

    //Emite la factura de la estadía; la respuesta dice cuánto falta cobrar o cuánto se le debe al cliente
    [HttpPost("reservas/{id:int}/checkout")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Editar)]
    public Task<ResultadoCheckOut> CheckOut(int id, CancellationToken ct) => recepcion.CheckOutAsync(id, ct);

    [HttpGet("reservas/{id:int}/tarjetas")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Ver)]
    public Task<List<TarjetaDto>> Tarjetas(int id, CancellationToken ct) => recepcion.ListarTarjetasAsync(id, ct);

    //Una tarjeta activa por huésped de la habitación; tokenQR solo viene en esta respuesta
    [HttpPost("reservas/{id:int}/lineas/{idLinea:int}/tarjetas")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Crear)]
    public async Task<IActionResult> EmitirTarjeta(int id, int idLinea, CancellationToken ct)
    {
        var tarjeta = await recepcion.EmitirTarjetaAsync(id, idLinea, ct);
        return StatusCode(StatusCodes.Status201Created, tarjeta);
    }

    [HttpPost("tarjetas/{idTarjeta:int}/revocacion")]
    [Permiso(Modulos.Recepcion, AccionPermiso.Editar)]
    public async Task<IActionResult> RevocarTarjeta(int idTarjeta, CancellationToken ct)
    {
        await recepcion.RevocarTarjetaAsync(idTarjeta, ct);
        return NoContent();
    }
}

//Lo llama la cerradura o el lector de QR de la puerta, no una persona: se autentica con la cabecera
//X-Clave-Dispositivo = Cerraduras:Clave (user secrets). Sin esa configuración el endpoint no existe
[ApiController]
[AllowAnonymous]
[Route("api/accesos")]
public sealed class AccesosController(ServicioRecepcion recepcion, IConfiguration configuracion) : ControllerBase
{
    [HttpPost("validar")]
    public async Task<ActionResult<ResultadoAcceso>> Validar(
        SolicitudAcceso solicitud, [FromHeader(Name = "X-Clave-Dispositivo")] string? claveDispositivo, CancellationToken ct)
    {
        var clave = configuracion["Cerraduras:Clave"];
        if (string.IsNullOrWhiteSpace(clave)) return NotFound();
        if (claveDispositivo is null
            || !CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(clave), Encoding.UTF8.GetBytes(claveDispositivo)))
            throw new ExcepcionNegocio(TipoError.NoAutorizado, "Dispositivo no autorizado.");

        return await recepcion.ValidarAccesoAsync(solicitud, ct);
    }
}
