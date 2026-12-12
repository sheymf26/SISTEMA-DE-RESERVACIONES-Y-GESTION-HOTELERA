using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Facturacion;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using System.ComponentModel.DataAnnotations;

namespace Hotel.Api.Controllers;

[ApiController, AllowAnonymous, Route("api/territorio-fiscal")]
public sealed class TerritorioFiscalController(ServicioFacturacion servicio) : ControllerBase
{
    [HttpGet]
    public Task<List<UnidadTerritorial>> Listar([FromQuery, RegularExpression("^[1-7]$")] string? provincia,
        [FromQuery, RegularExpression("^[1-7][0-9]{2}$")] string? canton, CancellationToken ct) =>
        servicio.TerritorioAsync(provincia, canton, ct);
}

[ApiController, Route("api/clientes/{id:int}/datos-fiscales")]
public sealed class DatosFiscalesController(ServicioFacturacion servicio) : ControllerBase
{
    [HttpGet, Permiso(Modulos.Reservas, AccionPermiso.Ver)]
    public Task<PerfilFiscalDto?> Obtener(int id, [FromQuery, Range(1, int.MaxValue)] int? version, CancellationToken ct) => servicio.ObtenerPerfilFiscalAsync(id, ct, version);
    [HttpPut, Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public Task<PerfilFiscalDto> Guardar(int id, DatosPerfilFiscal datos, CancellationToken ct) => servicio.GuardarPerfilFiscalAsync(id, datos, ct);
}

[ApiController, Authorize(Policy = Politicas.Cliente), Route("api/mis-datos-fiscales")]
public sealed class MisDatosFiscalesController(ServicioFacturacion servicio) : ControllerBase
{
    [HttpGet] public Task<PerfilFiscalDto?> Obtener([FromQuery, Range(1, int.MaxValue)] int? version, CancellationToken ct) => servicio.ObtenerPerfilFiscalPropioAsync(ct, version);
    [HttpPut] public Task<PerfilFiscalDto> Guardar(DatosPerfilFiscal datos, CancellationToken ct) => servicio.GuardarPerfilFiscalPropioAsync(datos, ct);
}

[ApiController, Route("api/reservas/{id:int}/facturacion")]
public sealed class PreferenciaFacturaReservaController(ServicioFacturacion servicio) : ControllerBase
{
    [HttpPut, Permiso(Modulos.Reservas, AccionPermiso.Editar)]
    public Task<PreferenciaFacturaReservaDto> Guardar(int id, SolicitudPreferenciaFactura datos, CancellationToken ct) =>
        servicio.GuardarPreferenciaAsync(id, datos, false, ct);
}

[ApiController, Authorize(Policy = Politicas.Cliente), Route("api/mis-reservas/{id:int}/facturacion")]
public sealed class MiPreferenciaFacturaReservaController(ServicioFacturacion servicio) : ControllerBase
{
    [HttpPut] public Task<PreferenciaFacturaReservaDto> Guardar(int id, SolicitudPreferenciaFactura datos, CancellationToken ct) =>
        servicio.GuardarPreferenciaAsync(id, datos, true, ct);
}
