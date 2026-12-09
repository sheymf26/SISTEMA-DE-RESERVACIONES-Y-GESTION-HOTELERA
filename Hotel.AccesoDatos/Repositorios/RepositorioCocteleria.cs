using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Cocina;

namespace Hotel.AccesoDatos.Repositorios;

//Coctelería por procedimientos coc.* (migración 012). El pedido se crea con coc.sp_CrearPedido (@SoloBar = 1)
public sealed class RepositorioCocteleria(EjecutorSp sp) : IRepositorioCocteleria
{
    public async Task<PanelBar> PanelAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelBar>("coc.sp_PanelBar", new { IdUsuario = idUsuario }, ct) ?? new PanelBar();

    public async Task<List<LineaBarDto>> ListarAsync(FiltroBar f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<LineaBarDto>("coc.sp_ListarBar",
            new { IdUsuario = idUsuario, f.Estado, f.Fecha, f.Pagina, f.Tamano }, ct)).ToList();

    public async Task<int> CrearPedidoAsync(SolicitudPedidoBar s, string itemsJson, CancellationToken ct)
    {
        var p = new DynamicParameters(new
        {
            s.IdReservaHabitacion, Items = itemsJson, s.Notas, s.Destino, s.Ubicacion, SoloBar = true
        });
        p.Add("IdPedido", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("coc.sp_CrearPedido", p, ct);
        return p.Get<int>("IdPedido");
    }

    public Task IniciarAsync(int idPedidoDetalle, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_IniciarPreparacionBar", new { IdPedidoDetalle = idPedidoDetalle, IdUsuario = idUsuario }, ct);

    public Task MarcarListoAsync(int idPedidoDetalle, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_MarcarListoBar", new { IdPedidoDetalle = idPedidoDetalle, IdUsuario = idUsuario }, ct);

    public async Task<List<ProductoBarDto>> ListarProductosAsync(bool soloDisponibles, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<ProductoBarDto>("coc.sp_ListarProductosBar",
            new { IdUsuario = idUsuario, SoloDisponibles = soloDisponibles }, ct)).ToList();

    public Task ReportarAgotadoAsync(int idProducto, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_ReportarAgotadoBar", new { IdProducto = idProducto, IdUsuario = idUsuario }, ct);

    public async Task<List<CategoriaAreaDto>> ListarCategoriasAsync(int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<CategoriaAreaDto>("coc.sp_ListarCategoriasArea", new { IdUsuario = idUsuario }, ct)).ToList();

    public Task CambiarAreaCategoriaAsync(int idCategoria, string area, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("coc.sp_CambiarAreaCategoria", new { IdCategoria = idCategoria, Area = area, IdUsuario = idUsuario }, ct);

    public async Task<List<EstadiaActivaDto>> BuscarEstadiasAsync(string? texto, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<EstadiaActivaDto>("coc.sp_BuscarEstadiasActivas", new { IdUsuario = idUsuario, Texto = texto }, ct)).ToList();
}
