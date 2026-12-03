using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Reportes;

namespace Hotel.AccesoDatos.Repositorios;

//Todo por procedimientos rep.* (migración 010)
public sealed class RepositorioReportes(EjecutorSp sp) : IRepositorioReportes
{
    public async Task<List<FilaIngresos>> IngresosAsync(int idUsuario, DateOnly desde, DateOnly hasta, string agrupacion, CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaIngresos>("rep.sp_Ingresos",
            new { IdUsuario = idUsuario, Desde = desde, Hasta = hasta, Agrupacion = agrupacion }, ct)).ToList();

    public async Task<List<FilaOcupacion>> OcupacionAsync(int idUsuario, DateOnly desde, DateOnly hasta, CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaOcupacion>("rep.sp_Ocupacion", new { IdUsuario = idUsuario, Desde = desde, Hasta = hasta }, ct)).ToList();

    public async Task<List<FilaClienteFrecuente>> ClientesFrecuentesAsync(int idUsuario, DateOnly desde, DateOnly hasta, int top,
                                                                          CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaClienteFrecuente>("rep.sp_ClientesFrecuentes",
            new { IdUsuario = idUsuario, Desde = desde, Hasta = hasta, Top = top }, ct)).ToList();

    public async Task<List<FilaProductoVendido>> ProductosMasVendidosAsync(int idUsuario, DateOnly desde, DateOnly hasta, int top,
                                                                           CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaProductoVendido>("rep.sp_ProductosMasVendidos",
            new { IdUsuario = idUsuario, Desde = desde, Hasta = hasta, Top = top }, ct)).ToList();

    public async Task<ResumenDia> ResumenDiaAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<ResumenDia>("rep.sp_ResumenDia", new { IdUsuario = idUsuario }, ct)
        ?? throw new InvalidOperationException("rep.sp_ResumenDia no devolvió datos.");
}
