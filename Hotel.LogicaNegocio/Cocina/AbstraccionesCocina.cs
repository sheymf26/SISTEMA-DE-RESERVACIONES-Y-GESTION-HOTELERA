namespace Hotel.LogicaNegocio.Cocina;

//Menú: CRUD directo (rol_api tiene INSERT/UPDATE sobre coc.CategoriaMenu y coc.ProductoMenu).
//Pedidos: SOLO por coc.sp_CrearPedido, sp_CambiarEstadoPedido y sp_CancelarPedido; lectura por EF y coc.vw_SeguimientoPedido
public interface IRepositorioCocina
{
    //Menú
    Task<List<CategoriaMenuDto>> ListarCategoriasAsync(bool incluirInactivas, CancellationToken ct);
    Task<int> CrearCategoriaAsync(DatosCategoriaMenu datos, CancellationToken ct);
    Task<bool> ActualizarCategoriaAsync(int idCategoria, DatosCategoriaMenu datos, CancellationToken ct);
    Task<List<ProductoMenuDto>> ListarProductosAsync(int? idCategoria, bool incluirNoDisponibles, CancellationToken ct);
    Task<ProductoMenuDto?> ObtenerProductoAsync(int idProducto, CancellationToken ct);
    Task<int> CrearProductoAsync(DatosProductoMenu datos, CancellationToken ct);
    Task<bool> ActualizarProductoAsync(int idProducto, DatosProductoMenu datos, CancellationToken ct);
    Task<bool> CambiarDisponibilidadAsync(int idProducto, bool disponible, CancellationToken ct);
    Task<List<CategoriaMenuPublica>> ObtenerMenuPublicoAsync(CancellationToken ct);

    //Pedidos
    Task<int> CrearPedidoAsync(int idReservaHabitacion, string itemsJson, string? notas, int? idClienteSolicitante, CancellationToken ct,
                               string? destino = null, string? ubicacion = null);
    Task CambiarEstadoAsync(int idPedido, string estado, int idUsuario, CancellationToken ct);
    Task CancelarAsync(int idPedido, string motivo, int? idClienteSolicitante, int? idUsuario, CancellationToken ct);
    Task<PaginaPedidos> ListarAsync(FiltroPedidos filtro, IReadOnlyCollection<string>? estados, CancellationToken ct);
    Task<PedidoDto?> ObtenerAsync(int idPedido, CancellationToken ct);
    Task<int?> ObtenerClienteDePedidoAsync(int idPedido, CancellationToken ct);
    Task<List<HabitacionEstadiaActiva>> ListarHabitacionesActivasAsync(int idCliente, CancellationToken ct);
}
