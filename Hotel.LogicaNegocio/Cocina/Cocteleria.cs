using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Cocina;

//Módulo COCTELERIA (migración 012): bebidas del bar para el restaurante, la habitación o la piscina,
//siempre a la cuenta de una estadía activa. El mesero las registra; el bartender las prepara por línea.
//No cobra ni cambia precios: "agotado" solo saca el producto del menú

//Entrada

public sealed record SolicitudPedidoBar(
    [Range(1, int.MaxValue, ErrorMessage = "Indique la habitación de la estadía.")] int IdReservaHabitacion,
    [Required, MinLength(1, ErrorMessage = "Agregue al menos una bebida."), MaxLength(30)] List<ItemPedido> Items,
    [Required, RegularExpression("^(RESTAURANTE|HABITACION|PISCINA)$",
        ErrorMessage = "Destino: RESTAURANTE, HABITACION o PISCINA.")] string Destino,
    [StringLength(30)] string? Ubicacion = null,     // mesa o lugar en la piscina (obligatorio fuera de la habitación)
    [StringLength(300)] string? Notas = null);

public sealed class FiltroBar : FiltroPaginado
{
    public string? Estado { get; init; }             // PENDIENTE,EN_PREPARACION,LISTO,ENTREGADO,CANCELADO (por defecto en curso)
    public DateOnly? Fecha { get; init; }
    public FiltroBar() => Tamano = 100;
}

public sealed record SolicitudAreaCategoria(
    [Required, RegularExpression("^(COCINA|BAR)$", ErrorMessage = "Área: COCINA o BAR.")] string Area);

//Salida

public sealed class PanelBar
{
    public int Pendientes { get; init; }
    public int EnPreparacion { get; init; }
    public int Listos { get; init; }
    public int EntregadosHoy { get; init; }
}

//Pedido | Mesa/Habitación | Bebida | Cantidad | Estado
public sealed class LineaBarDto
{
    public int TotalFilas { get; init; }
    public int IdPedidoDetalle { get; init; }
    public int IdPedido { get; init; }
    public string Destino { get; init; } = "";
    public string? Ubicacion { get; init; }
    public string Habitacion { get; init; } = "";
    public int IdProducto { get; init; }
    public string Producto { get; init; } = "";
    public short Cantidad { get; init; }
    public string EstadoLinea { get; init; } = "";
    public string EstadoPedido { get; init; } = "";
    public bool SoloBar { get; init; }
    public string? Notas { get; init; }
    public DateTime FechaPedido { get; init; }
    public DateTime? FechaInicio { get; init; }
    public DateTime? FechaListo { get; init; }
    public string? Bartender { get; init; }
}

public sealed class ProductoBarDto
{
    public int IdProducto { get; init; }
    public string Nombre { get; init; } = "";
    public string? Descripcion { get; init; }
    public decimal Precio { get; init; }
    public int? Stock { get; init; }
    public bool Disponible { get; init; }
    public string Categoria { get; init; } = "";
}

public sealed class CategoriaAreaDto
{
    public int IdCategoria { get; init; }
    public string Nombre { get; init; } = "";
    public string Area { get; init; } = "";
    public bool Activa { get; init; }
    public int Productos { get; init; }
}

public sealed class EstadiaActivaDto
{
    public int IdReservaHabitacion { get; init; }
    public int IdReserva { get; init; }
    public string CodigoReserva { get; init; } = "";
    public string Habitacion { get; init; } = "";
    public string Huesped { get; init; } = "";
    public DateTime FechaSalida { get; init; }
}

public interface IRepositorioCocteleria
{
    Task<PanelBar> PanelAsync(int idUsuario, CancellationToken ct);
    Task<List<LineaBarDto>> ListarAsync(FiltroBar f, int idUsuario, CancellationToken ct);
    Task<int> CrearPedidoAsync(SolicitudPedidoBar s, string itemsJson, CancellationToken ct);
    Task IniciarAsync(int idPedidoDetalle, int idUsuario, CancellationToken ct);
    Task MarcarListoAsync(int idPedidoDetalle, int idUsuario, CancellationToken ct);
    Task<List<ProductoBarDto>> ListarProductosAsync(bool soloDisponibles, int idUsuario, CancellationToken ct);
    Task ReportarAgotadoAsync(int idProducto, int idUsuario, CancellationToken ct);
    Task<List<CategoriaAreaDto>> ListarCategoriasAsync(int idUsuario, CancellationToken ct);
    Task CambiarAreaCategoriaAsync(int idCategoria, string area, int idUsuario, CancellationToken ct);
    Task<List<EstadiaActivaDto>> BuscarEstadiasAsync(string? texto, int idUsuario, CancellationToken ct);
}

public sealed class ServicioCocteleria(IRepositorioCocteleria repo, IRepositorioCocina cocina, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelBar> PanelAsync(CancellationToken ct) => repo.PanelAsync(IdUsuario, ct);

    public async Task<ResultadoPaginado<LineaBarDto>> ListarAsync(FiltroBar f, CancellationToken ct) =>
        ResultadoPaginado<LineaBarDto>.Desde(await repo.ListarAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    //El mesero registra las bebidas; aparecen al instante en el tablero del bar
    public async Task<PedidoDto> CrearPedidoAsync(SolicitudPedidoBar s, CancellationToken ct)
    {
        _ = IdUsuario;
        var items = JsonSerializer.Serialize(s.Items.Select(i => new { i.IdProducto, i.Cantidad }));
        var id = await repo.CrearPedidoAsync(s with { Ubicacion = s.Ubicacion?.Trim(), Notas = s.Notas?.Trim() }, items, ct);
        return await ObtenerPedidoAsync(id, ct);
    }

    public async Task<PedidoDto> ObtenerPedidoAsync(int idPedido, CancellationToken ct) =>
        await cocina.ObtenerAsync(idPedido, ct) ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "El pedido no existe.");

    public Task IniciarAsync(int idPedidoDetalle, CancellationToken ct) => repo.IniciarAsync(idPedidoDetalle, IdUsuario, ct);

    public Task MarcarListoAsync(int idPedidoDetalle, CancellationToken ct) => repo.MarcarListoAsync(idPedidoDetalle, IdUsuario, ct);

    public Task<List<ProductoBarDto>> ListarProductosAsync(bool soloDisponibles, CancellationToken ct) =>
        repo.ListarProductosAsync(soloDisponibles, IdUsuario, ct);

    public Task ReportarAgotadoAsync(int idProducto, CancellationToken ct) => repo.ReportarAgotadoAsync(idProducto, IdUsuario, ct);

    public Task<List<CategoriaAreaDto>> ListarCategoriasAsync(CancellationToken ct) => repo.ListarCategoriasAsync(IdUsuario, ct);

    public Task CambiarAreaCategoriaAsync(int idCategoria, SolicitudAreaCategoria s, CancellationToken ct) =>
        repo.CambiarAreaCategoriaAsync(idCategoria, s.Area, IdUsuario, ct);

    public Task<List<EstadiaActivaDto>> BuscarEstadiasAsync(string? texto, CancellationToken ct) =>
        repo.BuscarEstadiasAsync(texto, IdUsuario, ct);
}
