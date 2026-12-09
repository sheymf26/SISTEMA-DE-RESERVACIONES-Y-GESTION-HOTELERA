using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Habitaciones;

namespace Hotel.AccesoDatos.Repositorios;

//Limpieza y mantenimiento por procedimientos hab.* (migración 012); cada uno vuelve a exigir su permiso
public sealed class RepositorioLimpiezaMantenimiento(EjecutorSp sp) : IRepositorioLimpiezaMantenimiento
{
    //Limpieza

    public async Task<PanelLimpieza> PanelLimpiezaAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelLimpieza>("hab.sp_PanelLimpieza", new { IdUsuario = idUsuario }, ct) ?? new PanelLimpieza();

    public async Task<List<LimpiezaHabitacionDto>> ListarLimpiezaAsync(FiltroLimpieza f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<LimpiezaHabitacionDto>("hab.sp_ListarLimpieza",
            new { IdUsuario = idUsuario, f.Estado, f.IdEdificio, f.Pagina, f.Tamano }, ct)).ToList();

    public Task IniciarLimpiezaAsync(int idHabitacion, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_IniciarLimpieza", new { IdHabitacion = idHabitacion, IdUsuario = idUsuario }, ct);

    public Task<EstadoHabitacionDto?> FinalizarLimpiezaAsync(int idHabitacion, string? observaciones, int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<EstadoHabitacionDto>("hab.sp_FinalizarLimpieza",
            new { IdHabitacion = idHabitacion, Observaciones = observaciones?.Trim(), IdUsuario = idUsuario }, ct);

    public async Task<List<RegistroLimpiezaDto>> HistorialLimpiezaAsync(int idHabitacion, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<RegistroLimpiezaDto>("hab.sp_HistorialLimpieza",
            new { IdHabitacion = idHabitacion, IdUsuario = idUsuario }, ct)).ToList();

    //Mantenimiento

    public async Task<PanelMantenimiento> PanelMantenimientoAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelMantenimiento>("hab.sp_PanelMantenimiento", new { IdUsuario = idUsuario }, ct)
        ?? new PanelMantenimiento();

    public async Task<List<SolicitudMantenimientoDto>> ListarSolicitudesAsync(FiltroMantenimiento f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<SolicitudMantenimientoDto>("hab.sp_ListarSolicitudesMantenimiento", new
        {
            IdUsuario = idUsuario, f.Estado, f.Prioridad, f.IdHabitacion, f.SoloAsignadasAMi, f.Pagina, f.Tamano
        }, ct)).ToList();

    public Task<DetalleSolicitudMantenimiento?> ObtenerSolicitudAsync(int idSolicitud, int idUsuario, CancellationToken ct) =>
        sp.ConsultarVariosAsync("hab.sp_ObtenerSolicitudMantenimiento", new { IdSolicitud = idSolicitud, IdUsuario = idUsuario },
            async r =>
            {
                var solicitud = await r.ReadFirstOrDefaultAsync<SolicitudMantenimientoDto>();
                var notas = (await r.ReadAsync<NotaMantenimientoDto>()).ToList();
                return solicitud is null ? null : new DetalleSolicitudMantenimiento(solicitud, notas);
            }, ct);

    public async Task<int> ReportarAsync(SolicitudReporteMantenimiento s, int? idSolicitudOrigen, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new
        {
            s.IdHabitacion, Ubicacion = s.Ubicacion?.Trim(), Descripcion = s.Descripcion.Trim(), s.Prioridad, s.FueraDeServicio,
            s.IdTecnico, IdSolicitudOrigen = idSolicitudOrigen, IdUsuario = idUsuario
        });
        p.Add("IdSolicitud", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("hab.sp_ReportarMantenimiento", p, ct);
        return p.Get<int>("IdSolicitud");
    }

    public Task AsignarTecnicoAsync(int idSolicitud, int idTecnico, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_AsignarTecnicoMantenimiento", new { IdSolicitud = idSolicitud, IdTecnico = idTecnico, IdUsuario = idUsuario }, ct);

    public Task IniciarReparacionAsync(int idSolicitud, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_IniciarReparacion", new { IdSolicitud = idSolicitud, IdUsuario = idUsuario }, ct);

    public Task RegistrarNotaAsync(int idSolicitud, string texto, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_RegistrarNotaMantenimiento", new { IdSolicitud = idSolicitud, Texto = texto.Trim(), IdUsuario = idUsuario }, ct);

    public Task FinalizarReparacionAsync(int idSolicitud, string resultado, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_FinalizarReparacion", new { IdSolicitud = idSolicitud, Resultado = resultado.Trim(), IdUsuario = idUsuario }, ct);

    public Task CancelarSolicitudAsync(int idSolicitud, string motivo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_CancelarSolicitudMantenimiento", new { IdSolicitud = idSolicitud, Motivo = motivo.Trim(), IdUsuario = idUsuario }, ct);

    public Task AutorizarDisponibilidadAsync(int idHabitacion, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_AutorizarDisponibilidad", new { IdHabitacion = idHabitacion, IdUsuario = idUsuario }, ct);

    public async Task<List<TecnicoMantenimientoDto>> ListarTecnicosAsync(int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<TecnicoMantenimientoDto>("hab.sp_ListarTecnicosMantenimiento", new { IdUsuario = idUsuario }, ct)).ToList();
}
