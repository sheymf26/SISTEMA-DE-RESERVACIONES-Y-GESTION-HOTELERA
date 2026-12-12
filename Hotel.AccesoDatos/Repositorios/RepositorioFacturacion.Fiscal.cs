using System.Text.Json;
using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.AccesoDatos.Repositorios;

public sealed partial class RepositorioFacturacion
{
    public async Task<List<UnidadTerritorial>> TerritorioAsync(string? provincia, string? canton, CancellationToken ct) =>
        (await sp.ConsultarAsync<UnidadTerritorial>("fac.sp_TerritorioFiscal", new { Provincia = provincia, Canton = canton }, ct)).ToList();

    public Task<PerfilFiscalDto?> ObtenerPerfilFiscalAsync(int idCliente, int idUsuario, bool propio, CancellationToken ct, int? version = null) =>
        sp.ConsultarUnoAsync<PerfilFiscalDto>("fac.sp_ObtenerPerfilFiscal", new { IdCliente = idCliente, IdUsuario = idUsuario, Propio = propio, Version = version }, ct);

    public async Task<PerfilFiscalDto> GuardarPerfilFiscalAsync(int idCliente, DatosPerfilFiscal d, int idUsuario, bool propio, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PerfilFiscalDto>("fac.sp_GuardarPerfilFiscal", new
        {
            IdCliente = idCliente, IdUsuario = idUsuario, Propio = propio,
            d.NombreRazonSocial, d.NombreComercial, d.TipoIdentificacion, d.Identificacion, d.CodigoActividad,
            d.Provincia, d.Canton, d.Distrito, d.OtrasSenas, d.CodigoPaisTelefono, d.Telefono, d.Correo, d.VersionEsperada
        }, ct) ?? throw new InvalidOperationException("No se devolvió el perfil fiscal guardado.");

    public async Task<PreferenciaFacturaReservaDto> GuardarPreferenciaAsync(int idReserva, SolicitudPreferenciaFactura d, int idUsuario, bool propio, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PreferenciaFacturaReservaDto>("fac.sp_GuardarPreferenciaReserva",
            new { IdReserva = idReserva, d.Modalidad, d.IdPerfilFiscal, IdUsuario = idUsuario, Propio = propio }, ct)
        ?? throw new InvalidOperationException("No se devolvió la preferencia de facturación.");

    public async Task<DatosComprobanteDto?> ObtenerDatosComprobanteAsync(int idFactura, CancellationToken ct)
    {
        var fila = await sp.ConsultarUnoAsync<FilaDatosComprobante>("fac.sp_DatosComprobante", new { IdFactura = idFactura }, ct);
        if (fila is null) return null;
        return new(fila.Modalidad, fila.IdentificadorPublico,
            Leer<PerfilFiscalDto>(fila.PerfilFiscalJson), Leer<EmisorComprobante>(fila.EmisorJson),
            Leer<List<PagoComprobante>>(fila.PagosJson) ?? [], fila.FechaEmisionUtc);
    }

    public Task<EmisorComprobante?> ObtenerEmisorActualAsync(CancellationToken ct) =>
        sp.ConsultarUnoAsync<EmisorComprobante>("fac.sp_EmisorConfigurado", null, ct);

    private static T? Leer<T>(string? json) => string.IsNullOrWhiteSpace(json) ? default : JsonSerializer.Deserialize<T>(json);
}
