using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Aprobaciones;

namespace Hotel.AccesoDatos.Repositorios;

//Aprobaciones por procedimientos adm.* y los de cada módulo que crean solicitudes (migración 012).
//rol_api no lee ni escribe tablas de adm: todo pasa por procedimientos
public sealed class RepositorioAprobaciones(EjecutorSp sp) : IRepositorioAprobaciones
{
    public async Task<PanelAprobaciones> PanelAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelAprobaciones>("adm.sp_PanelAprobaciones", new { IdUsuario = idUsuario }, ct) ?? new PanelAprobaciones();

    public async Task<List<SolicitudAprobacionDto>> ListarAsync(FiltroSolicitudes f, bool soloPropias, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<SolicitudAprobacionDto>("adm.sp_ListarSolicitudes", new
        {
            IdUsuario = idUsuario, f.Estado, f.Tipo, f.Desde, f.Hasta, SoloPropias = soloPropias, f.Pagina, f.Tamano
        }, ct)).ToList();

    public Task<SolicitudAprobacionDto?> ObtenerAsync(int idSolicitud, int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<SolicitudAprobacionDto>("adm.sp_ObtenerSolicitud", new { IdSolicitud = idSolicitud, IdUsuario = idUsuario }, ct);

    //Al aprobar, la operación se ejecuta dentro del mismo procedimiento (puede devolver filas de otros procedimientos: se ignoran)
    public Task ResolverAsync(int idSolicitud, bool aprobar, string motivo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_ResolverSolicitud", new { IdSolicitud = idSolicitud, Aprobar = aprobar, Motivo = motivo, IdUsuario = idUsuario }, ct);

    public Task CancelarAsync(int idSolicitud, string? motivo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_CancelarSolicitud", new { IdSolicitud = idSolicitud, Motivo = motivo, IdUsuario = idUsuario }, ct);

    public Task<int> SolicitarExcepcionAsync(SolicitudExcepcion s, int idUsuario, CancellationToken ct) =>
        CrearAsync("adm.sp_SolicitarExcepcion", new { Resumen = s.Resumen.Trim(), Motivo = s.Motivo.Trim(), IdUsuario = idUsuario }, ct);

    public Task<int> SolicitarDescuentoAsync(int idReserva, SolicitudDescuentoExtraordinario s, int idUsuario, CancellationToken ct) =>
        CrearAsync("res.sp_SolicitarDescuentoExtraordinario",
            new { IdReserva = idReserva, s.Tipo, s.Valor, s.AplicaA, Motivo = s.Motivo.Trim(), IdUsuario = idUsuario }, ct);

    public Task<int> SolicitarCancelacionAsync(int idReserva, SolicitudCancelacionExcepcional s, int idUsuario, CancellationToken ct) =>
        CrearAsync("res.sp_SolicitarCancelacionExcepcional",
            new { IdReserva = idReserva, s.PorcentajePenalizacion, Motivo = s.Motivo.Trim(), IdUsuario = idUsuario }, ct);

    public Task<int> SolicitarDevolucionAsync(int idReserva, SolicitudDevolucionExcepcional s, int idUsuario, CancellationToken ct) =>
        CrearAsync("res.sp_SolicitarDevolucionExcepcional",
            new { IdReserva = idReserva, s.Monto, s.Metodo, Motivo = s.Motivo.Trim(), IdUsuario = idUsuario }, ct);

    public Task<int?> SolicitarCambioSalarioAsync(int idEmpleado, string tipoSalario, decimal monto, string? motivo, int idUsuario,
                                                 CancellationToken ct) =>
        CrearOpcionalAsync("rh.sp_SolicitarCambioSalario",
            new { IdEmpleado = idEmpleado, TipoSalario = tipoSalario, MontoSalario = monto, Motivo = motivo, IdUsuario = idUsuario }, ct);

    public Task<int?> SolicitarCambioTarifaAsync(int idTipoHabitacion, decimal precioNoche, decimal precioPersonaExtra, string? motivo,
                                                int idUsuario, CancellationToken ct) =>
        CrearOpcionalAsync("hab.sp_SolicitarCambioTarifa", new
        {
            IdTipoHabitacion = idTipoHabitacion, PrecioNoche = precioNoche, PrecioPersonaExtra = precioPersonaExtra,
            Motivo = motivo, IdUsuario = idUsuario
        }, ct);

    public Task<int?> SolicitarCambioPrecioAsync(int idProducto, decimal precio, string? motivo, int idUsuario, CancellationToken ct) =>
        CrearOpcionalAsync("coc.sp_SolicitarCambioPrecio", new { IdProducto = idProducto, Precio = precio, Motivo = motivo, IdUsuario = idUsuario }, ct);

    private async Task<int> CrearAsync(string procedimiento, object parametros, CancellationToken ct) =>
        await CrearOpcionalAsync(procedimiento, parametros, ct)
        ?? throw new InvalidOperationException($"{procedimiento} no devolvió la solicitud.");

    private async Task<int?> CrearOpcionalAsync(string procedimiento, object parametros, CancellationToken ct)
    {
        var p = new DynamicParameters(parametros);
        p.Add("IdSolicitud", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync(procedimiento, p, ct);
        return p.Get<int?>("IdSolicitud");
    }
}
