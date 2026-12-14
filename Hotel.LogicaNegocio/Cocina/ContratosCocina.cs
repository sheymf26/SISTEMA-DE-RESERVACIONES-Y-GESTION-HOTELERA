using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Cocina;

//Formato de entrada; existencias, disponibilidad, etapas y estadía activa los valida la BD

//Entrada

public sealed record DatosCategoriaMenu(
    [Required(ErrorMessage = "Indique el nombre de la categoría."), StringLength(50)] string Nombre,
    bool Activa = true);

public sealed record DatosProductoMenu(
    [Range(1, int.MaxValue, ErrorMessage = "Indique la categoría.")] int IdCategoria,
    [Required(ErrorMessage = "Indique el nombre del producto."), StringLength(80)] string Nombre,
    [StringLength(300)] string? Descripcion,
    [MontoPositivo] decimal Precio,
    [Range(1, 180, ErrorMessage = "Los minutos de preparación deben estar entre 1 y 180.")] byte MinutosPreparacion,
    [Range(0, int.MaxValue, ErrorMessage = "Las existencias no pueden ser negativas.")] int? Stock = null,   // null = sin control
    [RegularExpression("^[0-9]{13}$", ErrorMessage = "El código CABYS tiene 13 dígitos.")] string? CodigoCabys = null,
    bool Disponible = true,
    [StringLength(500)] string? MotivoCambio = null);   // motivo para el Jefe General si el precio cambia más del 15 %

public sealed record SolicitudDisponibilidad(bool Disponible);

public sealed record ItemPedido(
    [Range(1, int.MaxValue, ErrorMessage = "Indique el producto.")] int IdProducto,
    [Range(1, 50, ErrorMessage = "La cantidad debe estar entre 1 y 50.")] short Cantidad);

//IdReservaHabitacion: la habitación de la estadía activa que hace el pedido (y a cuya cuenta se carga).
//Destino: HABITACION, o RESTAURANTE/PISCINA con Ubicacion (mesa o lugar); lo valida coc.sp_CrearPedido
public sealed record SolicitudPedido(
    [Range(1, int.MaxValue, ErrorMessage = "Indique la habitación de la estadía.")] int IdReservaHabitacion,
    [Required, MinLength(1, ErrorMessage = "Agregue al menos un producto."), MaxLength(30)] List<ItemPedido> Items,
    [StringLength(300)] string? Notas = null,
    [RegularExpression("^(HABITACION|RESTAURANTE|PISCINA)$", ErrorMessage = "Destino: HABITACION, RESTAURANTE o PISCINA.")] string? Destino = null,
    [StringLength(30)] string? Ubicacion = null);

//Cocina: CONFIRMADO, EN_PREPARACION, EMPAQUETADO | Servicio a la habitación: EN_CAMINO, ENTREGADO
public sealed record SolicitudEstadoPedido(
    [Required, RegularExpression("^(CONFIRMADO|EN_PREPARACION|EMPAQUETADO|EN_CAMINO|ENTREGADO)$",
        ErrorMessage = "Estado inválido: CONFIRMADO, EN_PREPARACION, EMPAQUETADO, EN_CAMINO o ENTREGADO.")] string Estado);

public sealed record SolicitudCancelacionPedido(
    [Required(ErrorMessage = "Indique el motivo de la cancelación."), StringLength(200)] string Motivo);

public sealed class FiltroPedidos
{
    public string? Estado { get; init; }            // uno o varios separados por coma: PENDIENTE,CONFIRMADO
    public bool SoloActivos { get; init; }          // sin ENTREGADO ni CANCELADO
    public DateOnly? Fecha { get; init; }           // fecha del pedido
    public int? IdReserva { get; init; }
    public string? Habitacion { get; init; }        // código, p. ej. B-305
    public int? IdCliente { get; init; }
    [Range(1, int.MaxValue)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 50;
}

//Salida

public sealed record CategoriaMenuDto(int IdCategoria, string Nombre, bool Activa, int Productos);

public sealed record ProductoMenuDto(
    int IdProducto, int IdCategoria, string Categoria, string Nombre, string? Descripcion, decimal Precio,
    byte MinutosPreparacion, int? Stock, string? CodigoCabys, bool Disponible);

//Menú que ve el huésped: categorías activas con productos disponibles y con existencias
public sealed record CategoriaMenuPublica(int IdCategoria, string Nombre, List<ProductoMenuPublico> Productos);

public sealed record ProductoMenuPublico(int IdProducto, string Nombre, string? Descripcion, decimal Precio, byte MinutosPreparacion);

//Fila de coc.vw_SeguimientoPedido (tiempos estimados y progreso calculados por la BD)
public sealed record SeguimientoPedido(
    int IdPedido, int IdReservaHabitacion, string Habitacion, string Estado, int Etapa, DateTime FechaPedido,
    decimal Subtotal, decimal CargoServicio, decimal Impuesto, decimal Total,
    int? MinutosRestantes, DateTime? HoraEstimadaEntrega, int? Progreso, bool PuedeCancelarse);

public sealed record LineaPedidoDto(int IdProducto, string Producto, short Cantidad, decimal PrecioUnitario, decimal Subtotal);

public sealed record CambioEstadoPedido(string? EstadoAnterior, string EstadoNuevo, DateTime Fecha);

public sealed record PedidoDto(
    SeguimientoPedido Seguimiento, int IdReserva, string CodigoReserva, string Cliente, string? Notas,
    string? MotivoCancelacion, bool Facturado, List<LineaPedidoDto> Lineas, List<CambioEstadoPedido> Historial)
{
    //HABITACION, RESTAURANTE o PISCINA; Ubicacion = mesa o lugar cuando no es la habitación
    public string Destino { get; init; } = "HABITACION";
    public string? Ubicacion { get; init; }
}

public sealed record PaginaPedidos(int Total, int Pagina, int Tamano, List<SeguimientoPedido> Items);

//Habitaciones de la estadía en curso del cliente (para elegir a cuál va el pedido)
public sealed record HabitacionEstadiaActiva(int IdReservaHabitacion, int IdReserva, string CodigoReserva, string Habitacion,
                                             DateOnly FechaSalida);
