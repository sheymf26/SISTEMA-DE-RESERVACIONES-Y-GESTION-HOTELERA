using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Facturacion;

//Módulo FACTURACION (web) y "mis comprobantes" de la app. Un comprobante nunca se edita ni se borra:
//se anula con su nota de crédito y, si hace falta, se emite uno nuevo
public sealed class ServicioFacturacion(IRepositorioFacturacion repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    //En la app el cliente es el mismo usuario (IdCliente = IdUsuario = IdPersona)
    private int IdClienteActual => IdUsuario;

    public Task<List<UnidadTerritorial>> TerritorioAsync(string? provincia, string? canton, CancellationToken ct) =>
        repo.TerritorioAsync(provincia, canton, ct);

    public Task<PerfilFiscalDto?> ObtenerPerfilFiscalAsync(int idCliente, CancellationToken ct, int? version = null) =>
        repo.ObtenerPerfilFiscalAsync(idCliente, IdUsuario, false, ct, version);
    public Task<PerfilFiscalDto?> ObtenerPerfilFiscalPropioAsync(CancellationToken ct, int? version = null) =>
        repo.ObtenerPerfilFiscalAsync(IdClienteActual, IdUsuario, true, ct, version);
    public Task<PerfilFiscalDto> GuardarPerfilFiscalAsync(int idCliente, DatosPerfilFiscal datos, CancellationToken ct) =>
        repo.GuardarPerfilFiscalAsync(idCliente, datos.Normalizar(), IdUsuario, false, ct);
    public Task<PerfilFiscalDto> GuardarPerfilFiscalPropioAsync(DatosPerfilFiscal datos, CancellationToken ct) =>
        repo.GuardarPerfilFiscalAsync(IdClienteActual, datos.Normalizar(), IdUsuario, true, ct);
    public Task<PreferenciaFacturaReservaDto> GuardarPreferenciaAsync(int idReserva, SolicitudPreferenciaFactura datos, bool propio, CancellationToken ct) =>
        repo.GuardarPreferenciaAsync(idReserva, datos, IdUsuario, propio, ct);

    public Task<PaginaFacturas> ListarAsync(FiltroFacturas filtro, CancellationToken ct) => repo.ListarAsync(filtro, ct);

    public async Task<FacturaDto> ObtenerAsync(int idFactura, CancellationToken ct)
    {
        var factura = await repo.ObtenerAsync(idFactura, ct) ?? throw FacturaNoExiste();
        return factura with { DatosComprobante = await repo.ObtenerDatosComprobanteAsync(idFactura, ct) };
    }

    public async Task<ArchivoXml> ObtenerXmlAsync(int idFactura, bool respuesta, CancellationToken ct)
    {
        if (await repo.ObtenerClienteDeFacturaAsync(idFactura, ct) is null) throw FacturaNoExiste();
        return await repo.ObtenerXmlAsync(idFactura, respuesta, ct)
               ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, respuesta
                   ? "No existe una respuesta de simulación para este comprobante."
                   : "No existe XML de simulación para este comprobante.");
    }

    //Refacturar una estadía después de anular su comprobante (p. ej. receptor equivocado o un cargo que faltaba)
    public async Task<FacturaDto> GenerarFacturaEstadiaAsync(SolicitudFacturaEstadia s, CancellationToken ct)
    {
        var idFactura = await repo.GenerarFacturaEstadiaAsync(s.IdReserva, IdUsuario, ct);
        return await ObtenerAsync(idFactura, ct);
    }

    //Emite la nota de crédito por el total; la BD libera los pedidos para refacturar y avisa al cliente por correo
    public async Task<NotaCreditoEmitida> AnularAsync(int idFactura, SolicitudAnulacionFactura s, CancellationToken ct) =>
        await repo.AnularAsync(idFactura, s.Motivo.Trim(), IdUsuario, ct) ?? throw FacturaNoExiste();

    //App de clientes: solo sus comprobantes (uno ajeno responde igual que uno inexistente)

    public Task<PaginaFacturas> ListarPropiasAsync(FiltroFacturas f, CancellationToken ct) =>
        repo.ListarAsync(new FiltroFacturas
        {
            TipoDocumento = f.TipoDocumento, Estado = f.Estado, Desde = f.Desde, Hasta = f.Hasta, IdReserva = f.IdReserva,
            Texto = f.Texto, Pagina = f.Pagina, Tamano = f.Tamano, IdCliente = IdClienteActual
        }, ct);

    public async Task<FacturaDto> ObtenerPropiaAsync(int idFactura, CancellationToken ct)
    {
        await ExigirPropiaAsync(idFactura, ct);
        return await ObtenerAsync(idFactura, ct);
    }

    public async Task<ArchivoXml> ObtenerXmlPropioAsync(int idFactura, CancellationToken ct)
    {
        await ExigirPropiaAsync(idFactura, ct);
        return await ObtenerXmlAsync(idFactura, false, ct);
    }

    private async Task ExigirPropiaAsync(int idFactura, CancellationToken ct)
    {
        if (await repo.ObtenerClienteDeFacturaAsync(idFactura, ct) != IdClienteActual) throw FacturaNoExiste();
    }

    private static ExcepcionNegocio FacturaNoExiste() => new(TipoError.NoEncontrado, "El comprobante no existe.");
}
