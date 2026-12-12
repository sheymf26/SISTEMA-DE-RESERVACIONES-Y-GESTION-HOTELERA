using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.LogicaNegocio.Recepcion;

//Módulo RECEPCION: llegadas y salidas del día, check-in, check-out (genera la factura) y tarjetas QR.
//Las reglas (anticipo pagado, fechas, habitación lista, pedidos pendientes, una tarjeta por huésped) están en la BD
public sealed class ServicioRecepcion(
    IRepositorioRecepcion repo,
    IRepositorioReservas reservas,
    IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelRecepcion> ObtenerPanelAsync(FiltroPanelRecepcion filtro, CancellationToken ct) =>
        repo.ObtenerPanelAsync(filtro.Fecha, ct);
    public async Task<ReservaDetalle> NoShowAsync(int idReserva, SolicitudNoShow s, CancellationToken ct)
    {
        await repo.NoShowAsync(idReserva, s.Motivo.Trim(), IdUsuario, ct, s.MontoPagadoEsperado, s.PorcentajeEsperado);
        return await reservas.ObtenerDetalleAsync(idReserva, ct) ?? throw ReservaNoExiste();
    }

    //La habitación pasa a OCUPADA; después se emiten las tarjetas
    public async Task<ReservaDetalle> CheckInAsync(int idReserva, CancellationToken ct)
    {
        await repo.CheckInAsync(idReserva, IdUsuario, ct);
        return await reservas.ObtenerDetalleAsync(idReserva, ct) ?? throw ReservaNoExiste();
    }

    //Salida anticipada: se cobran solo las noches usadas. La factura queda PAGADA si lo pagado la cubre;
    //si no, el saldo se cobra con un PAGO_FINAL y si sobra se devuelve con un REEMBOLSO (/api/reservas/{id}/pagos)
    public async Task<ResultadoCheckOut> CheckOutAsync(int idReserva, CancellationToken ct) =>
        await repo.CheckOutAsync(idReserva, IdUsuario, ct) ?? throw ReservaNoExiste();

    //Tarjetas

    public async Task<List<TarjetaDto>> ListarTarjetasAsync(int idReserva, CancellationToken ct)
    {
        await ExigirReservaAsync(idReserva, ct);
        return await repo.ListarTarjetasAsync(idReserva, ct);
    }

    public async Task<TarjetaEmitida> EmitirTarjetaAsync(int idReserva, int idLinea, CancellationToken ct)
    {
        if (!await reservas.LineaPerteneceAsync(idReserva, idLinea, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "La habitación indicada no pertenece a la reservación.");

        var (token, hash) = TokenAleatorio.Generar();
        var idTarjeta = await repo.EmitirTarjetaAsync(idLinea, hash, "T-" + TokenAleatorio.Codigo(10), IdUsuario, ct);
        var tarjeta = await repo.ObtenerTarjetaAsync(idTarjeta, ct)
                      ?? throw new InvalidOperationException("hab.sp_EmitirTarjeta no dejó la tarjeta registrada.");
        return new TarjetaEmitida(tarjeta.IdTarjeta, tarjeta.CodigoTarjeta, token, tarjeta.ValidaHasta);
    }

    //Tarjeta perdida o huésped que se retira antes: la puerta deja de abrir con ella
    public async Task RevocarTarjetaAsync(int idTarjeta, CancellationToken ct)
    {
        var tarjeta = await repo.ObtenerTarjetaAsync(idTarjeta, ct)
                      ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La tarjeta no existe.");
        if (tarjeta.Estado != "ACTIVA")
            throw new ExcepcionNegocio(TipoError.Conflicto, $"La tarjeta ya está {tarjeta.Estado.ToLowerInvariant()}.");
        await repo.RevocarTarjetaAsync(idTarjeta, IdUsuario, ct);
    }

    //Cada intento (permitido o no) queda en hab.AccesoHabitacion
    public Task<ResultadoAcceso> ValidarAccesoAsync(SolicitudAcceso s, CancellationToken ct) =>
        repo.ValidarAccesoAsync(TokenAleatorio.Hash(s.Token), s.IdHabitacion, s.Medio, ct);

    private async Task ExigirReservaAsync(int idReserva, CancellationToken ct)
    {
        if (await reservas.ObtenerClienteDeReservaAsync(idReserva, ct) is null) throw ReservaNoExiste();
    }

    private static ExcepcionNegocio ReservaNoExiste() => new(TipoError.NoEncontrado, "La reservación no existe.");
}
