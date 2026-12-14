using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Cocina;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Menú que ve el huésped en la app (público: se puede mirar antes de iniciar sesión)
[ApiController]
[AllowAnonymous]
[Route("api/menu")]
public sealed class MenuController(ServicioCocina cocina) : ControllerBase
{
    [HttpGet]
    public Task<List<CategoriaMenuPublica>> Obtener(CancellationToken ct) => cocina.ObtenerMenuPublicoAsync(ct);
}

//Mantenimiento del menú (módulo COCINA)
[ApiController]
[Route("api/categorias-menu")]
public sealed class CategoriasMenuController(ServicioCocina cocina) : ControllerBase
{
    [HttpGet]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<List<CategoriaMenuDto>> Listar([FromQuery] bool incluirInactivas, CancellationToken ct) =>
        cocina.ListarCategoriasAsync(incluirInactivas, ct);

    [HttpPost]
    [Permiso(Modulos.Cocina, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosCategoriaMenu datos, CancellationToken ct)
    {
        var id = await cocina.CrearCategoriaAsync(datos, ct);
        return StatusCode(StatusCodes.Status201Created, new { idCategoria = id });
    }

    //Activa = false la oculta del menú de la app sin borrar su historial
    [HttpPut("{id:int}")]
    [Permiso(Modulos.Cocina, AccionPermiso.Editar)]
    public async Task<IActionResult> Actualizar(int id, DatosCategoriaMenu datos, CancellationToken ct)
    {
        await cocina.ActualizarCategoriaAsync(id, datos, ct);
        return NoContent();
    }
}

[ApiController]
[Route("api/productos-menu")]
public sealed class ProductosMenuController(ServicioCocina cocina) : ControllerBase
{
    //?idCategoria=2&incluirNoDisponibles=true
    [HttpGet]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<List<ProductoMenuDto>> Listar([FromQuery] int? idCategoria, [FromQuery] bool incluirNoDisponibles, CancellationToken ct) =>
        cocina.ListarProductosAsync(idCategoria, incluirNoDisponibles, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<ProductoMenuDto> Obtener(int id, CancellationToken ct) => cocina.ObtenerProductoAsync(id, ct);

    [HttpPost]
    [Permiso(Modulos.Cocina, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(DatosProductoMenu datos, CancellationToken ct)
    {
        var producto = await cocina.CrearProductoAsync(datos, ct);
        return CreatedAtAction(nameof(Obtener), new { id = producto.IdProducto }, producto);
    }

    [HttpPut("{id:int}")]
    [Permiso(Modulos.Cocina, AccionPermiso.Editar)]
    public Task<ProductoMenuDto> Actualizar(int id, DatosProductoMenu datos, CancellationToken ct) =>
        cocina.ActualizarProductoAsync(id, datos, ct);

    [HttpPatch("{id:int}/disponibilidad")]
    [Permiso(Modulos.Cocina, AccionPermiso.Editar)]
    public async Task<IActionResult> CambiarDisponibilidad(int id, SolicitudDisponibilidad solicitud, CancellationToken ct)
    {
        await cocina.CambiarDisponibilidadAsync(id, solicitud.Disponible, ct);
        return NoContent();
    }
}

//Tablero de cocina: confirmar, preparar y empaquetar. El SP vuelve a exigir COCINA:E en esas etapas
[ApiController]
[Route("api/cocina/pedidos")]
public sealed class PedidosCocinaController(ServicioCocina cocina) : ControllerBase
{
    //Por defecto PENDIENTE, CONFIRMADO y EN_PREPARACION; ?estado=EMPAQUETADO,ENTREGADO&fecha=2026-12-20 para otros
    [HttpGet]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<PaginaPedidos> Listar([FromQuery] FiltroPedidos filtro, CancellationToken ct) => cocina.ListarCocinaAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.Cocina, AccionPermiso.Ver)]
    public Task<PedidoDto> Obtener(int id, CancellationToken ct) => cocina.ObtenerAsync(id, ct);

    //Pedido tomado por teléfono para la habitación de un huésped
    [HttpPost]
    [Permiso(Modulos.Cocina, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(SolicitudPedido solicitud, CancellationToken ct)
    {
        var pedido = await cocina.CrearPedidoAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = pedido.Seguimiento.IdPedido }, pedido);
    }

    [HttpPut("{id:int}/estado")]
    [Permiso(Modulos.Cocina, AccionPermiso.Editar)]
    public Task<PedidoDto> CambiarEstado(int id, SolicitudEstadoPedido solicitud, CancellationToken ct) =>
        cocina.CambiarEstadoAsync(id, solicitud, ct);

    //Solo mientras esté PENDIENTE o CONFIRMADO; devuelve las existencias
    [HttpPost("{id:int}/cancelacion")]
    [Permiso(Modulos.Cocina, AccionPermiso.Anular)]
    public Task<PedidoDto> Cancelar(int id, SolicitudCancelacionPedido solicitud, CancellationToken ct) =>
        cocina.CancelarAsync(id, solicitud, ct);
}

//Tablero de meseros: llevar y entregar. El SP vuelve a exigir SERVICIO_HABITACION:E en esas etapas
[ApiController]
[Route("api/servicio-habitacion/pedidos")]
public sealed class PedidosServicioController(ServicioCocina cocina) : ControllerBase
{
    //Por defecto EMPAQUETADO y EN_CAMINO
    [HttpGet]
    [Permiso(Modulos.ServicioHabitacion, AccionPermiso.Ver)]
    public Task<PaginaPedidos> Listar([FromQuery] FiltroPedidos filtro, CancellationToken ct) => cocina.ListarServicioAsync(filtro, ct);

    [HttpGet("{id:int}")]
    [Permiso(Modulos.ServicioHabitacion, AccionPermiso.Ver)]
    public Task<PedidoDto> Obtener(int id, CancellationToken ct) => cocina.ObtenerAsync(id, ct);

    //El mesero toma el pedido (comida y bebida) en la mesa, la piscina o para la habitación
    [HttpPost]
    [Permiso(Modulos.ServicioHabitacion, AccionPermiso.Crear)]
    public async Task<IActionResult> Crear(SolicitudPedido solicitud, CancellationToken ct)
    {
        var pedido = await cocina.CrearPedidoAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = pedido.Seguimiento.IdPedido }, pedido);
    }

    [HttpPut("{id:int}/estado")]
    [Permiso(Modulos.ServicioHabitacion, AccionPermiso.Editar)]
    public Task<PedidoDto> CambiarEstado(int id, SolicitudEstadoPedido solicitud, CancellationToken ct) =>
        cocina.CambiarEstadoAsync(id, solicitud, ct);
}

//App de clientes: pedir a su habitación, seguir el pedido y cancelarlo mientras no esté en preparación
[ApiController]
[Authorize(Policy = Politicas.Cliente)]
[Route("api/mis-pedidos")]
public sealed class MisPedidosController(ServicioCocina cocina) : ControllerBase
{
    //Habitaciones de la estadía en curso (si no hay check-in, la lista viene vacía y no se puede pedir)
    [HttpGet("habitaciones")]
    public Task<List<HabitacionEstadiaActiva>> Habitaciones(CancellationToken ct) => cocina.ListarHabitacionesActivasAsync(ct);

    [HttpGet]
    public Task<PaginaPedidos> Listar([FromQuery] FiltroPedidos filtro, CancellationToken ct) => cocina.ListarPropiosAsync(filtro, ct);

    [HttpGet("{id:int}")]
    public Task<PedidoDto> Obtener(int id, CancellationToken ct) => cocina.ObtenerPropioAsync(id, ct);

    [HttpPost]
    public async Task<IActionResult> Crear(SolicitudPedido solicitud, CancellationToken ct)
    {
        var pedido = await cocina.CrearPropioAsync(solicitud, ct);
        return CreatedAtAction(nameof(Obtener), new { id = pedido.Seguimiento.IdPedido }, pedido);
    }

    [HttpPost("{id:int}/cancelacion")]
    public Task<PedidoDto> Cancelar(int id, SolicitudCancelacionPedido solicitud, CancellationToken ct) =>
        cocina.CancelarPropioAsync(id, solicitud, ct);
}
