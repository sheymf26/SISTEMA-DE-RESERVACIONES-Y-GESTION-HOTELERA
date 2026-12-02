using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Facturacion;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo FACTURACION: consulta de comprobantes (FE, TE y NC), refacturación, anulación y estado ante Hacienda (simulado)
[ApiController]
[Route("api/facturas")]
public sealed class FacturasController(ServicioFacturacion facturas, ServicioHacienda hacienda) : ControllerBase
{
    //Filtros: ?tipoDocumento=FE&estado=PAGADA&estadoHacienda=ACEPTADA&desde=2026-12-01&hasta=2026-12-31&idReserva=5&texto=RES-00
    [HttpGet]
    [Permiso(Modulos.Facturacion, AccionPermiso.Ver)]
    public Task<PaginaFacturas> Listar([FromQuery] FiltroFacturas filtro, CancellationToken ct) => facturas.ListarAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Ver)]
    public Task<FacturaDto> Obtener(int id, CancellationToken ct) => facturas.ObtenerAsync(id, ct);

    //?respuesta=true devuelve el mensaje de respuesta de Hacienda en vez del comprobante
    [HttpGet("{id:int}/xml")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Ver)]
    public async Task<IActionResult> Xml(int id, [FromQuery] bool respuesta, CancellationToken ct)
    {
        var archivo = await facturas.ObtenerXmlAsync(id, respuesta, ct);
        return File(archivo.Contenido, "application/xml", archivo.Nombre);
    }

    //El check-out ya factura; esto es para volver a facturar una estadía cuyo comprobante se anuló
    [HttpPost("estadia")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Crear)]
    public async Task<IActionResult> FacturarEstadia(SolicitudFacturaEstadia solicitud, CancellationToken ct)
    {
        var factura = await facturas.GenerarFacturaEstadiaAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = factura.IdFactura }, factura);
    }

    //Anular = emitir la nota de crédito por el total (Hacienda no permite borrar ni editar un comprobante)
    [HttpPost("{id:int}/anulacion")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Anular)]
    public Task<NotaCreditoEmitida> Anular(int id, SolicitudAnulacionFactura solicitud, CancellationToken ct) =>
        facturas.AnularAsync(id, solicitud, ct);

    //Envía ya el comprobante (sin esperar al servicio en segundo plano) y devuelve la respuesta de Hacienda
    [HttpPost("{id:int}/hacienda")]
    [Permiso(Modulos.Facturacion, AccionPermiso.Editar)]
    public Task<ResultadoHacienda> EnviarHacienda(int id, CancellationToken ct) => hacienda.ProcesarAsync(id, ct);
}

//App de clientes: solo sus propios comprobantes (uno ajeno responde 404)
[ApiController]
[Authorize(Policy = Politicas.Cliente)]
[Route("api/mis-facturas")]
public sealed class MisFacturasController(ServicioFacturacion facturas) : ControllerBase
{
    [HttpGet]
    public Task<PaginaFacturas> Listar([FromQuery] FiltroFacturas filtro, CancellationToken ct) => facturas.ListarPropiasAsync(filtro, ct);

    [HttpGet("{id:int}")]
    public Task<FacturaDto> Obtener(int id, CancellationToken ct) => facturas.ObtenerPropiaAsync(id, ct);

    [HttpGet("{id:int}/xml")]
    public async Task<IActionResult> Xml(int id, CancellationToken ct)
    {
        var archivo = await facturas.ObtenerXmlPropioAsync(id, ct);
        return File(archivo.Contenido, "application/xml", archivo.Nombre);
    }
}
