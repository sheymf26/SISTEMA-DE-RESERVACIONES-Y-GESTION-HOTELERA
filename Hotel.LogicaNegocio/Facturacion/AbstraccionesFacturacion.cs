namespace Hotel.LogicaNegocio.Facturacion;

//Comprobantes SOLO por procedimientos fac.* (rol_api no tiene INSERT/UPDATE sobre fac); lectura por EF sobre fac, res y dbo
public interface IRepositorioFacturacion
{
    Task<List<UnidadTerritorial>> TerritorioAsync(string? provincia, string? canton, CancellationToken ct);
    Task<PerfilFiscalDto?> ObtenerPerfilFiscalAsync(int idCliente, int idUsuario, bool propio, CancellationToken ct, int? version = null);
    Task<PerfilFiscalDto> GuardarPerfilFiscalAsync(int idCliente, DatosPerfilFiscal datos, int idUsuario, bool propio, CancellationToken ct);
    Task<PreferenciaFacturaReservaDto> GuardarPreferenciaAsync(int idReserva, SolicitudPreferenciaFactura datos, int idUsuario, bool propio, CancellationToken ct);
    Task<DatosComprobanteDto?> ObtenerDatosComprobanteAsync(int idFactura, CancellationToken ct);
    Task<EmisorComprobante?> ObtenerEmisorActualAsync(CancellationToken ct);
    Task<PaginaFacturas> ListarAsync(FiltroFacturas filtro, CancellationToken ct);
    Task<FacturaDto?> ObtenerAsync(int idFactura, CancellationToken ct);
    Task<int?> ObtenerClienteDeFacturaAsync(int idFactura, CancellationToken ct);
    Task<ArchivoXml?> ObtenerXmlAsync(int idFactura, bool respuesta, CancellationToken ct);

    Task<int> GenerarFacturaEstadiaAsync(int idReserva, int idUsuario, CancellationToken ct);
    Task<NotaCreditoEmitida?> AnularAsync(int idFactura, string motivo, int idUsuario, CancellationToken ct);

    //Hacienda
    Task<List<int>> ListarPorEnviarAsync(int maximo, CancellationToken ct);
    Task<ComprobanteHacienda?> ObtenerParaHaciendaAsync(int idFactura, CancellationToken ct);
    Task RegistrarEstadoHaciendaAsync(int idFactura, string estado, byte[]? xmlComprobante, byte[]? xmlRespuesta,
                                      string? mensaje, string? medioPago, CancellationToken ct);
}
