using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Cotizaciones;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo COTIZACIONES. Una cotización no bloquea habitaciones ni crea reservaciones; solo "conversion" lo hace,
//por el proceso normal (exige también RESERVAS:C). El PDF lo arma el front con GET {id} y GET /api/configuracion/hotel
[ApiController]
[Route("api/cotizaciones")]
public sealed class CotizacionesController(ServicioCotizaciones cotizaciones) : ControllerBase
{
    //Creadas, pendientes, aceptadas y vencidas
    [HttpGet("panel")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Ver)]
    public Task<PanelCotizaciones> Panel(CancellationToken ct) => cotizaciones.PanelAsync(ct);

    //Número | Cliente | Fecha | Total | Estado. ?estado=PENDIENTE|ACEPTADA|RECHAZADA|VENCIDA&texto=
    [HttpGet]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<CotizacionResumen>> Listar([FromQuery] FiltroCotizaciones filtro, CancellationToken ct) =>
        cotizaciones.ListarAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Ver)]
    public Task<CotizacionDetalle> Obtener(int id, CancellationToken ct) => cotizaciones.ObtenerAsync(id, ct);

    //Calcula precio por noche, noches, servicios, descuento, impuestos, total y anticipo sin guardar
    [HttpPost("calculo")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Crear)]
    public Task<CotizacionDetalle> Calcular(DatosCotizacion datos, CancellationToken ct) => cotizaciones.CalcularAsync(datos, ct);

    [HttpPost]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosCotizacion datos, CancellationToken ct)
    {
        var detalle = await cotizaciones.CrearAsync(datos, ct);
        return CreatedAtAction(nameof(Obtener), new { id = detalle.Cotizacion.IdCotizacion }, detalle);
    }

    //Recalcula con las tarifas vigentes y renueva la vigencia (solo PENDIENTE)
    [HttpPut("{id:int}")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Editar)]
    public Task<CotizacionDetalle> Actualizar(int id, DatosCotizacion datos, CancellationToken ct) =>
        cotizaciones.ActualizarAsync(id, datos, ct);

    [HttpPost("{id:int}/rechazo")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Editar)]
    public Task<CotizacionDetalle> Rechazar(int id, SolicitudRechazoCotizacion solicitud, CancellationToken ct) =>
        cotizaciones.RechazarAsync(id, solicitud, ct);

    //Convertir en reservación: vuelve a verificar disponibilidad y tarifas, bloqueo temporal y anticipo.
    //Devuelve la reservación PENDIENTE (se confirma al pagar el anticipo en /api/reservas/{id}/pagos)
    [HttpPost("{id:int}/conversion")]
    [Permiso(Modulos.Cotizaciones, AccionPermiso.Editar)]
    [Permiso(Modulos.Reservas, AccionPermiso.Crear)]
    public async Task<IActionResult> Convertir(int id, SolicitudConversion solicitud, CancellationToken ct)
    {
        ReservaDetalle reserva = await cotizaciones.ConvertirAsync(id, solicitud, ct);
        return StatusCode(StatusCodes.Status201Created, reserva);
    }
}
