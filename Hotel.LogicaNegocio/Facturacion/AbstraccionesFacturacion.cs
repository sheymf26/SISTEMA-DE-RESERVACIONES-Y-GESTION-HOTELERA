namespace Hotel.LogicaNegocio.Facturacion;

//Comprobantes SOLO por procedimientos fac.* (rol_api no tiene INSERT/UPDATE sobre fac); lectura por EF sobre fac, res y dbo
public interface IRepositorioFacturacion
{
    Task<PaginaFacturas> ListarAsync(FiltroFacturas filtro, CancellationToken ct);
    Task<FacturaDto?> ObtenerAsync(int idFactura, CancellationToken ct);
    Task<int?> ObtenerClienteDeFacturaAsync(int idFactura, CancellationToken ct);
    Task<ArchivoXml?> ObtenerXmlAsync(int idFactura, bool respuesta, CancellationToken ct);

    Task<int> GenerarFacturaEstadiaAsync(int idReserva, int idUsuario, CancellationToken ct);
    Task<NotaCreditoEmitida?> AnularAsync(int idFactura, string motivo, int idUsuario, CancellationToken ct);

    //Hacienda
    Task<List<int>> ListarPorEnviarAsync(int maximo, CancellationToken ct);
    Task<ComprobanteHacienda?> ObtenerParaHaciendaAsync(int idFactura, CancellationToken ct);
    Task<string> ObtenerIdentificacionEmisorAsync(CancellationToken ct);
    Task RegistrarEstadoHaciendaAsync(int idFactura, string estado, byte[]? xmlComprobante, byte[]? xmlRespuesta,
                                      string? mensaje, string? medioPago, CancellationToken ct);
}
