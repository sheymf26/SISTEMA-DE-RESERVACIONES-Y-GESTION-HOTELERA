using System.Data;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Cocina;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Cumple rol_api: menú por EF (INSERT/UPDATE concedidos), pedidos solo por coc.sp_*; lecturas por EF sin tocar seg.*
public sealed class RepositorioCocina(HotelDbContext db, EjecutorSp sp) : IRepositorioCocina
{
    //Menú

    public Task<List<CategoriaMenuDto>> ListarCategoriasAsync(bool incluirInactivas, CancellationToken ct) =>
        db.CategoriaMenu.AsNoTracking()
            .Where(c => incluirInactivas || c.Activa)
            .OrderBy(c => c.Nombre)
            .Select(c => new CategoriaMenuDto(c.IdCategoria, c.Nombre, c.Activa, c.ProductoMenu.Count))
            .ToListAsync(ct);

    public async Task<int> CrearCategoriaAsync(DatosCategoriaMenu d, CancellationToken ct)
    {
        var categoria = new CategoriaMenu { Nombre = d.Nombre, Activa = d.Activa };
        db.CategoriaMenu.Add(categoria);
        await db.SaveChangesAsync(ct);
        return categoria.IdCategoria;
    }

    public async Task<bool> ActualizarCategoriaAsync(int idCategoria, DatosCategoriaMenu d, CancellationToken ct) =>
        await db.CategoriaMenu.Where(c => c.IdCategoria == idCategoria)
            .ExecuteUpdateAsync(s => s.SetProperty(c => c.Nombre, d.Nombre).SetProperty(c => c.Activa, d.Activa), ct) > 0;

    public Task<List<ProductoMenuDto>> ListarProductosAsync(int? idCategoria, bool incluirNoDisponibles, CancellationToken ct) =>
        db.ProductoMenu.AsNoTracking()
            .Where(p => (idCategoria == null || p.IdCategoria == idCategoria) && (incluirNoDisponibles || p.Disponible))
            .OrderBy(p => p.IdCategoriaNavigation.Nombre).ThenBy(p => p.Nombre)
            .Select(p => new ProductoMenuDto(p.IdProducto, p.IdCategoria, p.IdCategoriaNavigation.Nombre, p.Nombre, p.Descripcion,
                                             p.Precio, p.MinutosPreparacion, p.Stock, p.CodigoCabys, p.Disponible))
            .ToListAsync(ct);

    public Task<ProductoMenuDto?> ObtenerProductoAsync(int idProducto, CancellationToken ct) =>
        db.ProductoMenu.AsNoTracking()
            .Where(p => p.IdProducto == idProducto)
            .Select(p => new ProductoMenuDto(p.IdProducto, p.IdCategoria, p.IdCategoriaNavigation.Nombre, p.Nombre, p.Descripcion,
                                             p.Precio, p.MinutosPreparacion, p.Stock, p.CodigoCabys, p.Disponible))
            .FirstOrDefaultAsync(ct);

    public async Task<int> CrearProductoAsync(DatosProductoMenu d, CancellationToken ct)
    {
        var producto = new ProductoMenu();
        Copiar(d, producto);
        db.ProductoMenu.Add(producto);
        await db.SaveChangesAsync(ct);
        return producto.IdProducto;
    }

    //Concurrencia por RowVer: si un pedido descontó existencias mientras tanto, EF lanza el conflicto (409)
    public async Task<bool> ActualizarProductoAsync(int idProducto, DatosProductoMenu d, CancellationToken ct)
    {
        var producto = await db.ProductoMenu.FirstOrDefaultAsync(p => p.IdProducto == idProducto, ct);
        if (producto is null) return false;
        Copiar(d, producto);
        await db.SaveChangesAsync(ct);
        return true;
    }

    public async Task<bool> CambiarDisponibilidadAsync(int idProducto, bool disponible, CancellationToken ct) =>
        await db.ProductoMenu.Where(p => p.IdProducto == idProducto)
            .ExecuteUpdateAsync(s => s.SetProperty(p => p.Disponible, disponible), ct) > 0;

    public Task<List<CategoriaMenuPublica>> ObtenerMenuPublicoAsync(CancellationToken ct) =>
        db.CategoriaMenu.AsNoTracking()
            .Where(c => c.Activa && c.ProductoMenu.Any(p => p.Disponible && (p.Stock == null || p.Stock > 0)))
            .OrderBy(c => c.Nombre)
            .Select(c => new CategoriaMenuPublica(c.IdCategoria, c.Nombre,
                c.ProductoMenu.Where(p => p.Disponible && (p.Stock == null || p.Stock > 0))
                    .OrderBy(p => p.Nombre)
                    .Select(p => new ProductoMenuPublico(p.IdProducto, p.Nombre, p.Descripcion, p.Precio, p.MinutosPreparacion))
                    .ToList()))
            .ToListAsync(ct);

    //Pedidos

    public async Task<int> CrearPedidoAsync(int idReservaHabitacion, string itemsJson, string? notas, int? idClienteSolicitante,
                                            CancellationToken ct, string? destino = null, string? ubicacion = null)
    {
        var parametros = new DynamicParameters(new
        {
            IdReservaHabitacion = idReservaHabitacion,
            Items = itemsJson,
            Notas = notas,
            IdClienteSolicitante = idClienteSolicitante,
            Destino = destino ?? "HABITACION",
            Ubicacion = ubicacion
        });
        parametros.Add("IdPedido", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("coc.sp_CrearPedido", parametros, ct);
        return parametros.Get<int>("IdPedido");
    }

    public Task CambiarEstadoAsync(int idPedido, string estado, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_CambiarEstadoPedido", new { IdPedido = idPedido, EstadoNuevo = estado, IdUsuario = idUsuario }, ct);

    public Task CancelarAsync(int idPedido, string motivo, int? idClienteSolicitante, int? idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_CancelarPedido", new
        {
            IdPedido = idPedido,
            Motivo = motivo,
            IdClienteSolicitante = idClienteSolicitante,
            IdUsuario = idUsuario
        }, ct);

    //El personal ve primero lo más viejo (en orden de llegada); el cliente, lo más reciente
    public async Task<PaginaPedidos> ListarAsync(FiltroPedidos f, IReadOnlyCollection<string>? estados, CancellationToken ct)
    {
        var consulta = db.vw_SeguimientoPedido.AsNoTracking();
        if (estados is { Count: > 0 }) consulta = consulta.Where(v => estados.Contains(v.Estado));
        if (f.SoloActivos) consulta = consulta.Where(v => v.Estado != "ENTREGADO" && v.Estado != "CANCELADO");
        if (f.Fecha is { } fecha)
        {
            var inicio = fecha.ToDateTime(TimeOnly.MinValue);
            var fin = inicio.AddDays(1);
            consulta = consulta.Where(v => v.FechaPedido >= inicio && v.FechaPedido < fin);
        }
        if (f.IdCliente is { } idCliente) consulta = consulta.Where(v => v.IdCliente == idCliente);
        if (f.IdReserva is { } idReserva)
            consulta = consulta.Where(v => db.ReservaHabitacion.Any(l => l.IdReservaHabitacion == v.IdReservaHabitacion && l.IdReserva == idReserva));
        if (!string.IsNullOrWhiteSpace(f.Habitacion))
        {
            var codigo = f.Habitacion.Trim().ToUpperInvariant();
            consulta = consulta.Where(v => v.Habitacion == codigo);
        }

        var total = await consulta.CountAsync(ct);
        var ordenada = f.IdCliente is null
            ? consulta.OrderBy(v => v.FechaPedido).ThenBy(v => v.IdPedido)
            : consulta.OrderByDescending(v => v.FechaPedido).ThenByDescending(v => v.IdPedido);
        var items = await ordenada
            .Skip((f.Pagina - 1) * f.Tamano).Take(f.Tamano)
            .Select(v => new SeguimientoPedido(v.IdPedido, v.IdReservaHabitacion, v.Habitacion, v.Estado, v.Etapa, v.FechaPedido,
                v.Subtotal, v.CargoServicio, v.Impuesto, v.Total ?? 0, v.MinutosRestantes, v.HoraEstimadaEntrega, v.Progreso,
                v.PuedeCancelarse ?? false))
            .ToListAsync(ct);
        return new PaginaPedidos(total, f.Pagina, f.Tamano, items);
    }

    public async Task<PedidoDto?> ObtenerAsync(int idPedido, CancellationToken ct)
    {
        var seguimiento = await db.vw_SeguimientoPedido.AsNoTracking()
            .Where(v => v.IdPedido == idPedido)
            .Select(v => new SeguimientoPedido(v.IdPedido, v.IdReservaHabitacion, v.Habitacion, v.Estado, v.Etapa, v.FechaPedido,
                v.Subtotal, v.CargoServicio, v.Impuesto, v.Total ?? 0, v.MinutosRestantes, v.HoraEstimadaEntrega, v.Progreso,
                v.PuedeCancelarse ?? false))
            .FirstOrDefaultAsync(ct);
        if (seguimiento is null) return null;

        var p = await db.Pedido.AsNoTracking().AsSplitQuery()
            .Where(x => x.IdPedido == idPedido)
            .Select(x => new
            {
                x.IdReservaHabitacionNavigation.IdReserva,
                CodigoReserva = x.IdReservaHabitacionNavigation.IdReservaNavigation.CodigoReserva!,
                Cliente = x.IdReservaHabitacionNavigation.IdReservaNavigation.IdClienteNavigation.IdClienteNavigation.Nombre + " "
                          + x.IdReservaHabitacionNavigation.IdReservaNavigation.IdClienteNavigation.IdClienteNavigation.Apellidos,
                x.Notas, x.MotivoCancelacion, x.Facturado,
                Destino = EF.Property<string>(x, "Destino"),
                Ubicacion = EF.Property<string?>(x, "Ubicacion"),
                Lineas = x.PedidoDetalle.OrderBy(d => d.IdPedidoDetalle)
                    .Select(d => new LineaPedidoDto(d.IdProducto, d.IdProductoNavigation.Nombre, d.Cantidad, d.PrecioUnitario, d.Subtotal ?? 0))
                    .ToList(),
                Historial = x.PedidoHistorial.OrderBy(h => h.IdHistorial)
                    .Select(h => new CambioEstadoPedido(h.EstadoAnterior, h.EstadoNuevo, h.Fecha))
                    .ToList()
            })
            .FirstAsync(ct);
        return new PedidoDto(seguimiento, p.IdReserva, p.CodigoReserva, p.Cliente, p.Notas, p.MotivoCancelacion, p.Facturado,
                             p.Lineas, p.Historial) { Destino = p.Destino, Ubicacion = p.Ubicacion };
    }

    public Task<int?> ObtenerClienteDePedidoAsync(int idPedido, CancellationToken ct) =>
        db.vw_SeguimientoPedido.AsNoTracking()
            .Where(v => v.IdPedido == idPedido)
            .Select(v => (int?)v.IdCliente)
            .FirstOrDefaultAsync(ct);

    public Task<List<HabitacionEstadiaActiva>> ListarHabitacionesActivasAsync(int idCliente, CancellationToken ct) =>
        db.ReservaHabitacion.AsNoTracking()
            .Where(l => l.Estado == "ACTIVA" && l.IdReservaNavigation.Estado == "CHECKIN" && l.IdReservaNavigation.IdCliente == idCliente)
            .OrderBy(l => l.IdReservaHabitacion)
            .Select(l => new HabitacionEstadiaActiva(l.IdReservaHabitacion, l.IdReserva, l.IdReservaNavigation.CodigoReserva!,
                                                     l.IdHabitacionNavigation.Codigo, l.FechaHasta))
            .ToListAsync(ct);

    private static void Copiar(DatosProductoMenu d, ProductoMenu p)
    {
        p.IdCategoria = d.IdCategoria;
        p.Nombre = d.Nombre;
        p.Descripcion = d.Descripcion;
        p.Precio = d.Precio;
        p.MinutosPreparacion = d.MinutosPreparacion;
        p.Stock = d.Stock;
        p.CodigoCabys = d.CodigoCabys;
        p.Disponible = d.Disponible;
    }
}
