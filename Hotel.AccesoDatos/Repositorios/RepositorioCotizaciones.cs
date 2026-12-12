using Hotel.LogicaNegocio.Validaciones;
using System.Data;
using Dapper;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Cotizaciones;

namespace Hotel.AccesoDatos.Repositorios;

//Cotizaciones por procedimientos res.* (migración 012). Calcular y guardar usan el mismo procedimiento
public sealed class RepositorioCotizaciones(EjecutorSp sp) : IRepositorioCotizaciones
{
    public async Task<PanelCotizaciones> PanelAsync(int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PanelCotizaciones>("res.sp_PanelCotizaciones", new { IdUsuario = idUsuario }, ct) ?? new PanelCotizaciones();

    public async Task<List<CotizacionResumen>> ListarAsync(FiltroCotizaciones f, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<CotizacionResumen>("res.sp_ListarCotizaciones", new
        {
            IdUsuario = idUsuario, f.Estado, f.Texto, f.Desde, f.Hasta, f.Pagina, f.Tamano
        }, ct)).ToList();

    public Task<CotizacionDetalle?> ObtenerAsync(int idCotizacion, int idUsuario, CancellationToken ct) =>
        sp.ConsultarVariosAsync("res.sp_ObtenerCotizacion", new { IdCotizacion = idCotizacion, IdUsuario = idUsuario }, LeerDetalleAsync, ct);

    public async Task<CotizacionDetalle> CalcularAsync(DatosCotizacion d, string habitacionesJson, string? serviciosJson, int idUsuario,
                                                       CancellationToken ct) =>
        await sp.ConsultarVariosAsync("res.sp_GuardarCotizacion", Parametros(null, d, habitacionesJson, serviciosJson, true, idUsuario),
            LeerDetalleAsync, ct)
        ?? throw new InvalidOperationException("res.sp_GuardarCotizacion no devolvió el cálculo.");

    public async Task<int> GuardarAsync(int? idCotizacion, DatosCotizacion d, string habitacionesJson, string? serviciosJson, int idUsuario,
                                        CancellationToken ct)
    {
        var p = Parametros(idCotizacion, d, habitacionesJson, serviciosJson, false, idUsuario);
        p.Add("IdCotizacionGuardada", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("res.sp_GuardarCotizacion", p, ct);
        return p.Get<int>("IdCotizacionGuardada");
    }

    public Task RechazarAsync(int idCotizacion, string motivo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_RechazarCotizacion", new { IdCotizacion = idCotizacion, Motivo = motivo, IdUsuario = idUsuario }, ct);

    //res.sp_CrearReserva devuelve sus propias filas: se ignoran y se usa el OUTPUT
    public async Task<int> ConvertirAsync(int idCotizacion, SolicitudConversion s, int idUsuario, CancellationToken ct)
    {
        var p = new DynamicParameters(new { IdCotizacion = idCotizacion, s.IdCliente, s.Canal, IdUsuario = idUsuario,
            s.VersionPoliticaAceptada, s.AceptaPolitica, ModalidadComprobante = s.Facturacion?.Modalidad ?? "NORMAL",
            IdPerfilFiscal = s.Facturacion?.IdPerfilFiscal });
        p.Add("IdReserva", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("res.sp_ConvertirCotizacion", p, ct);
        return p.Get<int>("IdReserva");
    }

    private static DynamicParameters Parametros(int? idCotizacion, DatosCotizacion d, string habitaciones, string? servicios, bool soloCalcular,
                                                int idUsuario) =>
        new(new
        {
            IdCotizacion = idCotizacion, d.IdCliente, NombreCliente = d.NombreCliente is null ? null : DatosEntrada.Texto(d.NombreCliente), Telefono = DatosEntrada.Telefono(d.Telefono),
            Correo = string.IsNullOrWhiteSpace(d.Correo) ? null : d.Correo.Trim().ToLowerInvariant(), d.FechaEntrada, d.FechaSalida, Habitaciones = habitaciones, Servicios = servicios,
            CodigoDescuento = d.CodigoDescuento?.Trim(), Observaciones = d.Observaciones?.Trim(), SoloCalcular = soloCalcular,
            IdUsuario = idUsuario
        });

    private static async Task<CotizacionDetalle?> LeerDetalleAsync(SqlMapper.GridReader r)
    {
        var encabezado = await r.ReadFirstOrDefaultAsync<TotalesCotizacion>();
        var habitaciones = (await r.ReadAsync<LineaCotizacionDto>()).ToList();
        var servicios = (await r.ReadAsync<ServicioCotizacionDto>()).ToList();
        return encabezado is null ? null : new CotizacionDetalle(encabezado, habitaciones, servicios);
    }
}
