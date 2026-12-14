using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//App de huéspedes (019): llave digital del titular y vehículo anunciado. Una reservación ajena responde 404
[ApiController]
[Authorize(Policy = Politicas.Cliente)]
[Route("api/mis-reservas/{id:int}")]
public sealed class MiEstadiaController(ServicioEstadiaCliente estadia) : ControllerBase
{
    [HttpGet("llaves")]
    public Task<List<LlaveHabitacionDto>> Llaves(int id, CancellationToken ct) => estadia.ListarLlavesAsync(id, ct);

    //El token del QR solo viaja en esta respuesta; emitir otra revoca la anterior
    [HttpPost("llaves/{idLinea:int}")]
    public async Task<IActionResult> EmitirLlave(int id, int idLinea, CancellationToken ct)
    {
        var llave = await estadia.EmitirLlaveAsync(id, idLinea, ct);
        Response.Headers.CacheControl = "no-store";
        return StatusCode(StatusCodes.Status201Created, llave);
    }

    [HttpPost("llaves/tarjetas/{idTarjeta:int}/revocacion")]
    public async Task<IActionResult> RevocarLlave(int id, int idTarjeta, CancellationToken ct)
    {
        await estadia.RevocarLlaveAsync(id, idTarjeta, ct);
        return NoContent();
    }

    [HttpGet("vehiculos")]
    public Task<List<VehiculoReservaDto>> Vehiculos(int id, CancellationToken ct) => estadia.ListarVehiculosAsync(id, ct);

    [HttpPost("vehiculos")]
    public Task<List<VehiculoReservaDto>> RegistrarVehiculo(int id, SolicitudVehiculo solicitud, CancellationToken ct) =>
        estadia.RegistrarVehiculoAsync(id, solicitud, ct);

    [HttpDelete("vehiculos/{idVehiculo:int}")]
    public Task<List<VehiculoReservaDto>> EliminarVehiculo(int id, int idVehiculo, CancellationToken ct) =>
        estadia.EliminarVehiculoAsync(id, idVehiculo, ct);
}
