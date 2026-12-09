using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo COCTELERIA: el mesero registra (C) y consulta (V); el bartender prepara y reporta agotados (E).
//Nadie de este módulo cobra ni cambia precios
[ApiController]
[Route("api/cocteleria")]
public sealed class CocteleriaController(ServicioCocteleria cocteleria) : ControllerBase
{
    [HttpGet("panel")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Ver)]
    public Task<PanelBar> Panel(CancellationToken ct) => cocteleria.PanelAsync(ct);

    //Pedido | Mesa/Habitación | Bebida | Cantidad | Estado. Por defecto lo que está en curso
    [HttpGet("lineas")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Ver)]
    public Task<ResultadoPaginado<LineaBarDto>> Lineas([FromQuery] FiltroBar filtro, CancellationToken ct) =>
        cocteleria.ListarAsync(filtro, ct);

    //Bebidas a la mesa del restaurante, a la habitación o a la piscina (a la cuenta de la estadía)
    [HttpPost("pedidos")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(SolicitudPedidoBar solicitud, CancellationToken ct)
    {
        var pedido = await cocteleria.CrearPedidoAsync(solicitud, ct);
        return CreatedAtAction(nameof(Pedido), new { id = pedido.Seguimiento.IdPedido }, pedido);
    }

    [HttpGet("pedidos/{id:int}")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Ver)]
    public Task<PedidoDto> Pedido(int id, CancellationToken ct) => cocteleria.ObtenerPedidoAsync(id, ct);

    [HttpPost("lineas/{idDetalle:int}/inicio")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Editar)]
    public async Task<IActionResult> Iniciar(int idDetalle, CancellationToken ct)
    {
        await cocteleria.IniciarAsync(idDetalle, ct);
        return NoContent();
    }

    [HttpPost("lineas/{idDetalle:int}/listo")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Editar)]
    public async Task<IActionResult> Listo(int idDetalle, CancellationToken ct)
    {
        await cocteleria.MarcarListoAsync(idDetalle, ct);
        return NoContent();
    }

    [HttpGet("productos")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Ver)]
    public Task<List<ProductoBarDto>> Productos([FromQuery] bool soloDisponibles, CancellationToken ct) =>
        cocteleria.ListarProductosAsync(soloDisponibles, ct);

    [HttpPost("productos/{id:int}/agotado")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Editar)]
    public async Task<IActionResult> Agotado(int id, CancellationToken ct)
    {
        await cocteleria.ReportarAgotadoAsync(id, ct);
        return NoContent();
    }

    //Estadías activas para cargar el pedido (?texto= habitación, código o nombre)
    [HttpGet("estadias")]
    [Permiso(Modulos.Cocteleria, AccionPermiso.Ver)]
    public Task<List<EstadiaActivaDto>> Estadias([FromQuery] string? texto, CancellationToken ct) =>
        cocteleria.BuscarEstadiasAsync(texto, ct);
}

//Restaurante: qué categorías prepara el bar (las que no, las prepara la cocina)
[ApiController]
[Route("api/categorias-menu")]
public sealed class AreasCategoriaController(ServicioCocteleria cocteleria) : ControllerBase
{
    [HttpGet("areas")]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<List<CategoriaAreaDto>> Listar(CancellationToken ct) => cocteleria.ListarCategoriasAsync(ct);

    [HttpPatch("{id:int}/area")]
    [Permiso(Modulos.Cocina, AccionPermiso.Editar)]
    public async Task<IActionResult> Cambiar(int id, SolicitudAreaCategoria solicitud, CancellationToken ct)
    {
        await cocteleria.CambiarAreaCategoriaAsync(id, solicitud, ct);
        return NoContent();
    }
}
