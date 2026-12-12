using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Notificaciones;

namespace Hotel.AccesoDatos.Repositorios;

public sealed class RepositorioNotificaciones(EjecutorSp sp) : IRepositorioNotificaciones
{
    public async Task<List<NotificacionDto>> ListarAsync(int usuario, FiltroNotificaciones f, CancellationToken ct) =>
        (await sp.ConsultarAsync<NotificacionDto>("adm.sp_ListarNotificaciones", new { IdUsuario = usuario, f.Vista, f.Prioridad, f.Tipo, f.Departamento,
            Fecha = f.Fecha?.ToDateTime(TimeOnly.MinValue), f.Pagina, f.Tamano }, ct)).ToList();
    public Task<ResumenNotificaciones> ResumenAsync(int usuario, CancellationToken ct) =>
        sp.ConsultarVariosAsync("adm.sp_ResumenNotificaciones", new { IdUsuario = usuario }, async r => {
            var resumen = await r.ReadSingleAsync<ResumenNotificaciones>();
            resumen.Modulos = (await r.ReadAsync<ContadorModulo>()).ToList();
            return resumen;
        }, ct);
    public async Task<List<DiaNotificaciones>> CalendarioAsync(int usuario, DateOnly mes, CancellationToken ct) =>
        (await sp.ConsultarAsync<DiaNotificaciones>("adm.sp_CalendarioNotificaciones", new { IdUsuario = usuario, Mes = mes.ToDateTime(TimeOnly.MinValue) }, ct)).ToList();
    public Task LeerAsync(int usuario, long? id, long? hasta, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_LeerNotificacion", new { IdUsuario = usuario, IdNotificacion = id, Hasta = hasta }, ct);
    public async Task<long> CrearRecordatorioAsync(int usuario, SolicitudRecordatorio s, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<long>("adm.sp_CrearRecordatorio", new { IdUsuario = usuario, s.Clave, Titulo = s.Titulo.Trim(), Descripcion = s.Descripcion.Trim(),
            s.Prioridad, FechaProgramadaUtc = s.FechaProgramadaUtc.UtcDateTime }, ct);
    public Task CancelarRecordatorioAsync(int usuario, long id, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_CancelarRecordatorio", new { IdUsuario = usuario, IdNotificacion = id }, ct);
    public Task ProgramarAsync(CancellationToken ct) => sp.EjecutarAsync("adm.sp_ProgramarNotificaciones", ct: ct);
    public Task<EstadoEntregaNotificaciones> EstadoEntregaAsync(int usuario, CancellationToken ct) =>
        sp.ConsultarVariosAsync("adm.sp_EstadoEntregaNotificaciones", new { IdUsuario = usuario }, async r => {
            var resumen = await r.ReadSingleAsync<ResumenNotificaciones>();
            resumen.Modulos = (await r.ReadAsync<ContadorModulo>()).ToList();
            var revision = await r.ReadSingleAsync<RevisionEntrega>();
            return new EstadoEntregaNotificaciones(resumen, revision.RevisionCocina, revision.RevisionRecepcion);
        }, ct);
    private sealed class RevisionEntrega {
        public string RevisionCocina { get; init; } = "";
        public string RevisionRecepcion { get; init; } = "";
    }
}
