using System.Text.Json;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Aprobaciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Cocina;

//Módulos COCINA y SERVICIO_HABITACION (web) y pedidos desde la app. Existencias en tiempo real, tiempos estimados,
//etapas en orden y bloqueo de la cancelación una vez en preparación los aplica la BD.
//Los pedidos ENTREGADOS se cobran solos en la factura del check-out
public sealed class ServicioCocina(IRepositorioCocina repo, IRepositorioAprobaciones aprobaciones, IUsuarioActual usuarioActual)
{
    private static readonly string[] EtapasCocina = ["PENDIENTE", "CONFIRMADO", "EN_PREPARACION"];
    private static readonly string[] EtapasServicio = ["EMPAQUETADO", "EN_CAMINO"];

    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    private int IdClienteActual => IdUsuario;

    //Menú

    public Task<List<CategoriaMenuDto>> ListarCategoriasAsync(bool incluirInactivas, CancellationToken ct) =>
        repo.ListarCategoriasAsync(incluirInactivas, ct);

    public Task<int> CrearCategoriaAsync(DatosCategoriaMenu d, CancellationToken ct) =>
        repo.CrearCategoriaAsync(d with { Nombre = d.Nombre.Trim() }, ct);

    public async Task ActualizarCategoriaAsync(int idCategoria, DatosCategoriaMenu d, CancellationToken ct)
    {
        if (!await repo.ActualizarCategoriaAsync(idCategoria, d with { Nombre = d.Nombre.Trim() }, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "La categoría no existe.");
    }

    public Task<List<ProductoMenuDto>> ListarProductosAsync(int? idCategoria, bool incluirNoDisponibles, CancellationToken ct) =>
        repo.ListarProductosAsync(idCategoria, incluirNoDisponibles, ct);

    public async Task<ProductoMenuDto> ObtenerProductoAsync(int idProducto, CancellationToken ct) =>
        await repo.ObtenerProductoAsync(idProducto, ct) ?? throw ProductoNoExiste();

    public async Task<ProductoMenuDto> CrearProductoAsync(DatosProductoMenu d, CancellationToken ct)
    {
        var id = await repo.CrearProductoAsync(Limpiar(d), ct);
        return await ObtenerProductoAsync(id, ct);
    }

    //Cambiar el precio no afecta pedidos hechos: cada línea guardó el precio del momento
    //Un cambio de precio de más del 15 % hecho por alguien que no es el Jefe General queda pendiente de
    //aprobación (012): se guardan los demás datos con el precio actual
    public async Task<ProductoMenuDto> ActualizarProductoAsync(int idProducto, DatosProductoMenu d, CancellationToken ct)
    {
        var actual = await ObtenerProductoAsync(idProducto, ct);
        var idSolicitud = actual.Precio == d.Precio ? null
            : await aprobaciones.SolicitarCambioPrecioAsync(idProducto, d.Precio, d.MotivoCambio, IdUsuario, ct);
        var guardar = idSolicitud is null ? d : d with { Precio = actual.Precio };
        if (!await repo.ActualizarProductoAsync(idProducto, Limpiar(guardar), ct)) throw ProductoNoExiste();
        if (idSolicitud is int id) throw ServicioAprobaciones.Pendiente(id, "El cambio de precio de más del 15 %");
        return await ObtenerProductoAsync(idProducto, ct);
    }

    //"Se acabó": lo saca del menú de la app al instante
    public async Task CambiarDisponibilidadAsync(int idProducto, bool disponible, CancellationToken ct)
    {
        if (!await repo.CambiarDisponibilidadAsync(idProducto, disponible, ct)) throw ProductoNoExiste();
    }

    public Task<List<CategoriaMenuPublica>> ObtenerMenuPublicoAsync(CancellationToken ct) => repo.ObtenerMenuPublicoAsync(ct);

    //Pedidos del personal

    //Pedido tomado por teléfono para la habitación de un huésped
    public async Task<PedidoDto> CrearPedidoAsync(SolicitudPedido s, CancellationToken ct)
    {
        var id = await repo.CrearPedidoAsync(s.IdReservaHabitacion, ItemsJson(s), Limpiar(s.Notas), null, ct,
            s.Destino, Limpiar(s.Ubicacion));
        return await ObtenerAsync(id, ct);
    }

    //Tablero de cocina: lo que falta preparar (por defecto PENDIENTE, CONFIRMADO y EN_PREPARACION)
    public Task<PaginaPedidos> ListarCocinaAsync(FiltroPedidos f, CancellationToken ct) =>
        repo.ListarAsync(f, Estados(f) ?? EtapasCocina, ct);

    //Tablero de meseros: lo que falta llevar (por defecto EMPAQUETADO y EN_CAMINO)
    public Task<PaginaPedidos> ListarServicioAsync(FiltroPedidos f, CancellationToken ct) =>
        repo.ListarAsync(f, Estados(f) ?? EtapasServicio, ct);

    public async Task<PedidoDto> ObtenerAsync(int idPedido, CancellationToken ct) =>
        await repo.ObtenerAsync(idPedido, ct) ?? throw PedidoNoExiste();

    //El SP decide el módulo según la etapa: la cocina no marca ENTREGADO ni el mesero EN_PREPARACION
    public async Task<PedidoDto> CambiarEstadoAsync(int idPedido, SolicitudEstadoPedido s, CancellationToken ct)
    {
        await repo.CambiarEstadoAsync(idPedido, s.Estado, IdUsuario, ct);
        return await ObtenerAsync(idPedido, ct);
    }

    public async Task<PedidoDto> CancelarAsync(int idPedido, SolicitudCancelacionPedido s, CancellationToken ct)
    {
        await repo.CancelarAsync(idPedido, s.Motivo.Trim(), null, IdUsuario, ct);
        return await ObtenerAsync(idPedido, ct);
    }

    //App de clientes (un pedido ajeno responde igual que uno inexistente)

    public Task<List<HabitacionEstadiaActiva>> ListarHabitacionesActivasAsync(CancellationToken ct) =>
        repo.ListarHabitacionesActivasAsync(IdClienteActual, ct);

    public Task<PaginaPedidos> ListarPropiosAsync(FiltroPedidos f, CancellationToken ct) =>
        repo.ListarAsync(new FiltroPedidos
        {
            Estado = f.Estado, SoloActivos = f.SoloActivos, Fecha = f.Fecha, IdReserva = f.IdReserva,
            Pagina = f.Pagina, Tamano = f.Tamano, IdCliente = IdClienteActual
        }, Estados(f), ct);

    //sp_CrearPedido verifica que la habitación sea de una estadía activa del mismo cliente
    public async Task<PedidoDto> CrearPropioAsync(SolicitudPedido s, CancellationToken ct)
    {
        var id = await repo.CrearPedidoAsync(s.IdReservaHabitacion, ItemsJson(s), Limpiar(s.Notas), IdClienteActual, ct,
            s.Destino, Limpiar(s.Ubicacion));
        return await ObtenerAsync(id, ct);
    }

    public async Task<PedidoDto> ObtenerPropioAsync(int idPedido, CancellationToken ct)
    {
        await ExigirPropioAsync(idPedido, ct);
        return await ObtenerAsync(idPedido, ct);
    }

    //Solo mientras esté PENDIENTE o CONFIRMADO
    public async Task<PedidoDto> CancelarPropioAsync(int idPedido, SolicitudCancelacionPedido s, CancellationToken ct)
    {
        await ExigirPropioAsync(idPedido, ct);
        await repo.CancelarAsync(idPedido, s.Motivo.Trim(), IdClienteActual, null, ct);
        return await ObtenerAsync(idPedido, ct);
    }

    //Apoyo

    private async Task ExigirPropioAsync(int idPedido, CancellationToken ct)
    {
        if (await repo.ObtenerClienteDePedidoAsync(idPedido, ct) != IdClienteActual) throw PedidoNoExiste();
    }

    //OPENJSON del SP distingue mayúsculas: se envía con los nombres exactos que espera
    private static string ItemsJson(SolicitudPedido s) =>
        JsonSerializer.Serialize(s.Items.Select(i => new { i.IdProducto, i.Cantidad }));

    private static string[]? Estados(FiltroPedidos f) =>
        string.IsNullOrWhiteSpace(f.Estado)
            ? null
            : f.Estado.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                .Select(e => e.ToUpperInvariant()).ToArray();

    private static DatosProductoMenu Limpiar(DatosProductoMenu d) => d with
    {
        Nombre = d.Nombre.Trim(),
        Descripcion = Limpiar(d.Descripcion),
        CodigoCabys = Limpiar(d.CodigoCabys)
    };

    private static string? Limpiar(string? texto) => string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();

    private static ExcepcionNegocio ProductoNoExiste() => new(TipoError.NoEncontrado, "El producto no existe.");
    private static ExcepcionNegocio PedidoNoExiste() => new(TipoError.NoEncontrado, "El pedido no existe.");
}
