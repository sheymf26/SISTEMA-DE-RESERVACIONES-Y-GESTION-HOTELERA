using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Configuracion;

namespace Hotel.AccesoDatos.Repositorios;

//Configuración general por procedimientos adm.* (migración 012)
public sealed class RepositorioConfiguracion(EjecutorSp sp) : IRepositorioConfiguracion
{
    public Task<InformacionHotelDto?> ObtenerHotelAsync(CancellationToken ct) =>
        sp.ConsultarUnoAsync<InformacionHotelDto>("adm.sp_ObtenerInformacionHotel", null, ct);

    public Task GuardarHotelAsync(DatosHotel d, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_GuardarInformacionHotel", new
        {
            NombreHotel = d.NombreHotel.Trim(), Telefono = d.Telefono?.Trim(), Correo = d.Correo?.Trim(), Direccion = d.Direccion?.Trim(),
            IdUsuario = idUsuario
        }, ct);

    public async Task<string?> GuardarLogoAsync(string archivo, int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<string?>("adm.sp_GuardarLogoHotel", new { LogoArchivo = archivo, IdUsuario = idUsuario }, ct);

    public async Task<List<ParametroDto>> ListarParametrosAsync(string? categoria, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<ParametroDto>("adm.sp_ListarParametros", new { IdUsuario = idUsuario, Categoria = categoria }, ct)).ToList();

    public async Task<int?> ActualizarParametroAsync(string clave, decimal valor, string? motivo, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new { Clave = clave, Valor = valor, Motivo = motivo, IdUsuario = idUsuario });
        p.Add("IdSolicitud", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("adm.sp_ActualizarParametro", p, ct);
        return p.Get<int?>("IdSolicitud");
    }

    public async Task<List<HorarioServicioDto>> ListarHorariosAsync(int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<HorarioServicioDto>("adm.sp_ListarHorarios", new { IdUsuario = idUsuario }, ct)).ToList();

    public Task GuardarHorarioAsync(string servicio, DatosHorario d, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_GuardarHorario", new
        {
            Servicio = servicio, HoraApertura = d.HoraApertura.ToTimeSpan(), HoraCierre = d.HoraCierre.ToTimeSpan(), d.Activo, IdUsuario = idUsuario
        }, ct);

    public async Task<List<PreferenciaNotificacionDto>> ListarPreferenciasAsync(int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<PreferenciaNotificacionDto>("adm.sp_ListarPreferenciasNotificacion", new { IdUsuario = idUsuario }, ct)).ToList();

    public Task GuardarPreferenciaAsync(string tipo, bool activa, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("adm.sp_GuardarPreferenciaNotificacion", new { Tipo = tipo, Activa = activa, IdUsuario = idUsuario }, ct);
}
