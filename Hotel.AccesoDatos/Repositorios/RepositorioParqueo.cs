using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Parqueo;

namespace Hotel.AccesoDatos.Repositorios;

//Todo por procedimientos hab.*Parqueo (migración 012); cada uno vuelve a exigir el permiso PARQUEO
public sealed class RepositorioParqueo(EjecutorSp sp) : IRepositorioParqueo
{
    public async Task<PanelParqueo> PanelAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelParqueo>("hab.sp_PanelParqueo", new { IdUsuario = idUsuario }, ct) ?? new PanelParqueo();

    public async Task<List<EspacioParqueoDto>> ListarEspaciosAsync(int idUsuario, bool soloDisponibles, bool incluirInactivos,
                                                                   CancellationToken ct) =>
        (await sp.ConsultarAsync<EspacioParqueoDto>("hab.sp_ListarEspaciosParqueo",
            new { IdUsuario = idUsuario, SoloDisponibles = soloDisponibles, IncluirInactivos = incluirInactivos }, ct)).ToList();

    public async Task<int> GuardarEspacioAsync(int? idEspacio, DatosEspacioParqueo d, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new { IdEspacio = idEspacio, Codigo = d.Codigo.Trim(), Zona = d.Zona?.Trim(), d.Tipo, d.Activo, IdUsuario = idUsuario });
        p.Add("IdEspacioGuardado", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("hab.sp_GuardarEspacioParqueo", p, ct);
        return p.Get<int>("IdEspacioGuardado");
    }

    public async Task<int> RegistrarEntradaAsync(SolicitudEntradaParqueo s, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new
        {
            s.IdEspacio, s.IdReserva, s.Placa, s.TipoVehiculo, Observaciones = s.Observaciones?.Trim(), IdUsuario = idUsuario
        });
        p.Add("IdEstancia", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("hab.sp_RegistrarEntradaParqueo", p, ct);
        return p.Get<int>("IdEstancia");
    }

    public Task RegistrarSalidaAsync(int idEstancia, string? observaciones, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_RegistrarSalidaParqueo",
            new { IdEstancia = idEstancia, Observaciones = observaciones?.Trim(), IdUsuario = idUsuario }, ct);

    public Task ReasignarEspacioAsync(int idEstancia, int idEspacio, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_ReasignarEspacioParqueo",
            new { IdEstancia = idEstancia, IdEspacioNuevo = idEspacio, IdUsuario = idUsuario }, ct);

    public async Task<int> ReportarIncidenteAsync(SolicitudIncidenteParqueo s, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new
        {
            s.IdEspacio, s.IdEstancia, s.Tipo, Descripcion = s.Descripcion.Trim(), IdUsuario = idUsuario
        });
        p.Add("IdIncidente", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("hab.sp_ReportarIncidenteParqueo", p, ct);
        return p.Get<int>("IdIncidente");
    }

    public async Task<List<EstanciaParqueoDto>> HistorialAsync(FiltroHistorialParqueo f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<EstanciaParqueoDto>("hab.sp_HistorialParqueo", new
        {
            IdUsuario = idUsuario, f.Desde, f.Hasta, f.Placa, f.IdReserva, f.Pagina, f.Tamano
        }, ct)).ToList();

    public async Task<List<IncidenteParqueoDto>> IncidentesAsync(FiltroIncidentesParqueo f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<IncidenteParqueoDto>("hab.sp_ListarIncidentesParqueo",
            new { IdUsuario = idUsuario, f.Desde, f.Hasta, f.Pagina, f.Tamano }, ct)).ToList();

    public async Task<List<ReservaParqueoDto>> BuscarReservasAsync(string? texto, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<ReservaParqueoDto>("hab.sp_BuscarReservasParqueo", new { IdUsuario = idUsuario, Texto = texto }, ct)).ToList();
}
