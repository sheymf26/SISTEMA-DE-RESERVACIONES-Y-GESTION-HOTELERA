using System.Text.Json;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.LogicaNegocio.Reservas;

//Reservaciones para recepción (módulo RESERVAS) y para la app de clientes (solo las propias).
//Las reglas (disponibilidad, temporadas, descuentos, abonos, penalizaciones) están en los procedimientos res.*
public sealed class ServicioReservas(IRepositorioReservas repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    //En la app el cliente es la misma persona que el usuario (IdCliente = IdUsuario = IdPersona)
    private int IdClienteActual => IdUsuario;

    //Disponibilidad

    public async Task<List<DisponibilidadTipo>> BuscarDisponibilidadAsync(FiltroDisponibilidad f, CancellationToken ct)
    {
        var filas = await repo.BuscarDisponibilidadAsync(f.FechaEntrada!.Value, f.FechaSalida!.Value, f.Personas, f.IdTipoHabitacion, ct);
        return filas
            .GroupBy(x => x.IdTipoHabitacion)
            .Select(g =>
            {
                var t = g.First();
                return new DisponibilidadTipo(t.IdTipoHabitacion, t.Tipo, t.Descripcion, t.CapacidadBase, t.CapacidadMaxima,
                    t.CantidadCamas, t.TipoCama, t.MetrosCuadrados, t.PrecioBaseNoche, t.PrecioBasePersonaExtra,
                    t.SubtotalEstimado ?? 0, g.Count(),
                    g.Select(h => new HabitacionDisponible(h.IdHabitacion, h.Codigo, h.Edificio, h.Piso, LeerAmenidades(h.Amenidades)))
                     .ToList());
            })
            .ToList();
    }

    //Crear

    public Task<ReservaDetalle> CrearRecepcionAsync(SolicitudReserva s, CancellationToken ct)
    {
        if (s.IdCliente is not int idCliente)
            throw new ExcepcionNegocio(TipoError.Validacion, "Indique el cliente de la reservación.");
        return CrearAsync(s, idCliente, "RECEPCION", ct);
    }

    public Task<ReservaDetalle> CrearPropiaAsync(SolicitudReserva s, CancellationToken ct) =>
        CrearAsync(s, IdClienteActual, "APP", ct);

    private async Task<ReservaDetalle> CrearAsync(SolicitudReserva s, int idCliente, string canal, CancellationToken ct)
    {
        var contratoAnterior = !s.AceptaPolitica && s.VersionPoliticaAceptada is null;
        if ((contratoAnterior && (await repo.PoliticaVigenteAsync(ct)).AceptacionObligatoria)
            || (!contratoAnterior && (!s.AceptaPolitica || s.VersionPoliticaAceptada != 2)))
            throw new ExcepcionNegocio(TipoError.Validacion, "Debe aceptar o comunicar la política de cancelaciones vigente.");
        //OPENJSON del SP distingue mayúsculas: se envía con los nombres exactos que espera
        var habitaciones = JsonSerializer.Serialize(s.Habitaciones.Select(h => new
        {
            h.IdHabitacion, h.IdTipoHabitacion, h.Adultos, h.Ninos
        }));
        var id = await repo.CrearAsync(idCliente, s.FechaEntrada, s.FechaSalida, canal, habitaciones,
            Limpiar(s.CodigoDescuento)?.ToUpperInvariant(), Limpiar(s.Observaciones), IdUsuario, s.VersionPoliticaAceptada, s.AceptaPolitica, ct, s.Facturacion);
        return await ObtenerAsync(id, ct);
    }

    //Consultar

    public Task<PaginaReservas> ListarAsync(FiltroReservas filtro, CancellationToken ct) => repo.ListarAsync(filtro, ct);

    public Task<PaginaReservas> ListarPropiasAsync(FiltroReservas filtro, CancellationToken ct) =>
        repo.ListarAsync(new FiltroReservas
        {
            Estado = filtro.Estado, Desde = filtro.Desde, Hasta = filtro.Hasta, Texto = filtro.Texto,
            Pagina = filtro.Pagina, Tamano = filtro.Tamano, IdCliente = IdClienteActual
        }, ct);

    public async Task<ReservaDetalle> ObtenerAsync(int idReserva, CancellationToken ct)
    {
        var reserva = await repo.ObtenerDetalleAsync(idReserva, ct) ?? throw ReservaNoExiste();
        return reserva with
        {
            DevolucionCancelacion = await repo.ObtenerDevolucionAsync(idReserva, ct),
            CondicionesPolitica = await repo.CondicionesPoliticaAsync(idReserva, ct),
            PreferenciaFacturacion = await repo.PreferenciaFacturacionAsync(idReserva, ct)
        };
    }

    public async Task<ReservaDetalle> ObtenerPropiaAsync(int idReserva, CancellationToken ct)
    {
        await ExigirPropiaAsync(idReserva, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //Descuentos

    public async Task<ReservaDetalle> AplicarDescuentoAsync(int idReserva, SolicitudDescuento s, CancellationToken ct)
    {
        if (s.IdDescuento is null && string.IsNullOrWhiteSpace(s.Codigo))
            throw new ExcepcionNegocio(TipoError.Validacion, "Indique el descuento o su código.");
        await repo.AplicarDescuentoAsync(idReserva, s.IdDescuento, Limpiar(s.Codigo)?.ToUpperInvariant(), IdUsuario, null, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //La BD exige que sea un código PROMOCION y que rebaje más que el descuento actual
    public async Task<ReservaDetalle> AplicarCodigoPropioAsync(int idReserva, string? codigo, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(codigo))
            throw new ExcepcionNegocio(TipoError.Validacion, "Indique el código promocional.");
        await ExigirPropiaAsync(idReserva, ct);
        await repo.AplicarDescuentoAsync(idReserva, null, codigo.Trim().ToUpperInvariant(), IdUsuario, IdClienteActual, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //Pagos y cambios (recepción)

    //Al cubrir el anticipo, trg_Pago_Procesar confirma la reservación y reparte lo pagado en el plan de abonos
    public async Task<ReservaDetalle> RegistrarPagoAsync(int idReserva, SolicitudPago pago, CancellationToken ct)
    {
        await ExigirExisteAsync(idReserva, ct);
        if (pago.TipoMovimiento != "REEMBOLSO") ValidarCobro(await ObtenerAsync(idReserva, ct), pago.TipoMovimiento, pago.Monto);
        await repo.RegistrarPagoAsync(idReserva, pago with { Referencia = Limpiar(pago.Referencia) }, IdUsuario, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //App: el cliente paga con tarjeta (pasarela simulada). El tipo de movimiento lo decide el saldo:
    //mientras falte anticipo es ANTICIPO (y debe cubrirlo completo para confirmar); si salda todo, PAGO_FINAL; si no, ABONO
    public async Task<ReservaDetalle> PagarPropiaAsync(int idReserva, SolicitudPagoTarjeta s, CancellationToken ct)
    {
        await ExigirPropiaAsync(idReserva, ct);
        var reserva = await ObtenerAsync(idReserva, ct);
        if (reserva.Estado is not ("PENDIENTE" or "CONFIRMADA" or "CHECKIN"))
            throw new ExcepcionNegocio(TipoError.Conflicto, "Esta reservación ya no recibe pagos.");
        if (reserva.SaldoTotal <= 0)
            throw new ExcepcionNegocio(TipoError.Conflicto, "La reservación ya está pagada por completo.");
        if (s.Monto > reserva.SaldoTotal)
            throw new ExcepcionNegocio(TipoError.Validacion, $"El monto supera el saldo pendiente de ₡{Monto(reserva.SaldoTotal)}.");
        if (reserva.SaldoAnticipo > 0 && s.Monto < reserva.SaldoAnticipo)
            throw new ExcepcionNegocio(TipoError.Validacion,
                $"Para confirmar la reservación pague al menos el anticipo pendiente de ₡{Monto(reserva.SaldoAnticipo)}.");

        var tipo = reserva.SaldoAnticipo > 0 ? "ANTICIPO" : s.Monto == reserva.SaldoTotal ? "PAGO_FINAL" : "ABONO";
        //Costa Rica es UTC-6 todo el año (sin horario de verano)
        var autorizacion = PasarelaPagoSimulada.Autorizar(s, DateOnly.FromDateTime(DateTime.UtcNow.AddHours(-6)));
        await repo.RegistrarPagoAsync(idReserva, new SolicitudPago(tipo, "TARJETA", s.Monto, autorizacion.Referencia), IdUsuario, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //Si era el pago que cubría el anticipo, la BD devuelve la reservación a PENDIENTE con un plazo nuevo para pagar
    public async Task<ReservaDetalle> AnularPagoAsync(int idReserva, int idPago, SolicitudAnulacionPago s, CancellationToken ct)
    {
        if (!await repo.PagoPerteneceAsync(idReserva, idPago, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El pago no pertenece a la reservación.");
        await repo.AnularPagoAsync(idPago, s.Motivo.Trim(), IdUsuario, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    public async Task<ReservaDetalle> ModificarOcupacionAsync(int idReserva, int idLinea, SolicitudOcupacion s, CancellationToken ct)
    {
        await ExigirLineaAsync(idReserva, idLinea, ct);
        await repo.ModificarOcupacionAsync(idLinea, s.Adultos, s.Ninos, IdUsuario, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    public async Task<ReservaDetalle> CambiarHabitacionAsync(int idReserva, int idLinea, SolicitudCambioHabitacion s, CancellationToken ct)
    {
        await ExigirLineaAsync(idReserva, idLinea, ct);
        await repo.CambiarHabitacionAsync(idLinea, s with { Motivo = s.Motivo.Trim() }, IdUsuario, ct);
        return await ObtenerAsync(idReserva, ct);
    }

    //trg_Huesped_Capacidad impide registrar más huéspedes que personas en la línea
    public async Task<int> AgregarHuespedAsync(int idReserva, int idLinea, DatosHuesped datos, CancellationToken ct)
    {
        await ExigirLineaAsync(idReserva, idLinea, ct);
        return await repo.AgregarHuespedAsync(idLinea, datos, ct);
    }

    public async Task ActualizarHuespedAsync(int idReserva, int idLinea, int idHuesped, DatosHuesped datos, CancellationToken ct)
    {
        await ExigirLineaAsync(idReserva, idLinea, ct);
        if (!await repo.ActualizarHuespedAsync(idLinea, idHuesped, datos, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El huésped no existe en esa habitación de la reservación.");
    }

    //Cancelación

    public Task<PoliticaCancelacionVigente> PoliticaVigenteAsync(CancellationToken ct) => repo.PoliticaVigenteAsync(ct);

    public async Task<DevolucionCancelacionDto> ProcesarDevolucionAsync(int idReserva, SolicitudProcesoDevolucion s, CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(s.Motivo))
            throw new ExcepcionNegocio(TipoError.Validacion, "Indique el motivo y la evidencia del registro interno.");
        return await repo.ProcesarDevolucionAsync(idReserva, s with { Motivo = s.Motivo.Trim() }, IdUsuario, ct);
    }

    public async Task<CalculoCancelacion> SimularCancelacionAsync(int idReserva, CancellationToken ct) =>
        await repo.SimularCancelacionAsync(idReserva, ct) ?? throw ReservaNoExiste();

    public async Task<CalculoCancelacion> SimularCancelacionPropiaAsync(int idReserva, CancellationToken ct)
    {
        await ExigirPropiaAsync(idReserva, ct);
        return await SimularCancelacionAsync(idReserva, ct);
    }

    public async Task<CalculoCancelacion> CancelarAsync(int idReserva, SolicitudCancelacion s, CancellationToken ct) =>
        await repo.CancelarAsync(idReserva, s.Motivo.Trim(), s.MetodoReembolso, IdUsuario, null, ct) ?? throw ReservaNoExiste();

    public async Task<CalculoCancelacion> CancelarPropiaAsync(int idReserva, SolicitudCancelacion s, CancellationToken ct)
    {
        await ExigirPropiaAsync(idReserva, ct);
        return await repo.CancelarAsync(idReserva, s.Motivo.Trim(), s.MetodoReembolso, IdUsuario, IdClienteActual, ct)
               ?? throw ReservaNoExiste();
    }

    //Apoyo 

    private async Task ExigirExisteAsync(int idReserva, CancellationToken ct)
    {
        if (await repo.ObtenerClienteDeReservaAsync(idReserva, ct) is null) throw ReservaNoExiste();
    }

    //Una reservación ajena responde igual que una inexistente: no se revela que existe
    private async Task ExigirPropiaAsync(int idReserva, CancellationToken ct)
    {
        if (await repo.ObtenerClienteDeReservaAsync(idReserva, ct) != IdClienteActual) throw ReservaNoExiste();
    }

    private async Task ExigirLineaAsync(int idReserva, int idLinea, CancellationToken ct)
    {
        if (!await repo.LineaPerteneceAsync(idReserva, idLinea, ct))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "La habitación indicada no pertenece a la reservación.");
    }

    private static List<AmenidadDisponible> LeerAmenidades(string? json) =>
        string.IsNullOrWhiteSpace(json)
            ? []
            : JsonSerializer.Deserialize<List<AmenidadDisponible>>(json) ?? [];

    private static string? Limpiar(string? texto) => string.IsNullOrWhiteSpace(texto) ? null : texto.Trim();

    //Recepción: el tipo de movimiento debe ser coherente con el saldo y nunca se cobra más de lo que se debe.
    //Tras el check-out el saldo es el de la factura (consumos incluidos)
    private static void ValidarCobro(ReservaDetalle r, string tipo, decimal monto)
    {
        if (r.Estado is not ("PENDIENTE" or "CONFIRMADA" or "CHECKIN" or "CHECKOUT"))
            throw new ExcepcionNegocio(TipoError.Conflicto, "Esta reservación ya no recibe pagos.");
        var saldo = r.Operacion?.SaldoPorCobrar ?? Math.Max(r.SaldoTotal, 0);
        if (saldo <= 0)
            throw new ExcepcionNegocio(TipoError.Conflicto, "La reservación ya está pagada por completo: no hay saldo por cobrar.");
        if (monto > saldo)
            throw new ExcepcionNegocio(TipoError.Validacion, $"El monto supera el saldo pendiente de ₡{Monto(saldo)}.");
        switch (tipo)
        {
            case "ANTICIPO" when r.SaldoAnticipo <= 0:
                throw new ExcepcionNegocio(TipoError.Validacion, "El anticipo ya está cubierto: registre un abono o el pago final.");
            case "ANTICIPO" when monto < r.SaldoAnticipo:
                throw new ExcepcionNegocio(TipoError.Validacion,
                    $"El anticipo debe cubrir lo que falta del anticipo: ₡{Monto(r.SaldoAnticipo)}.");
            case "ABONO" when r.SaldoAnticipo > 0:
                throw new ExcepcionNegocio(TipoError.Validacion,
                    $"Primero debe cubrirse el anticipo pendiente de ₡{Monto(r.SaldoAnticipo)}.");
            case "PAGO_FINAL" when monto != saldo:
                throw new ExcepcionNegocio(TipoError.Validacion,
                    $"El pago final debe cubrir todo el saldo pendiente de ₡{Monto(saldo)}. Para pagar una parte, registre un abono.");
        }
    }

    private static string Monto(decimal monto) => monto.ToString("N2", System.Globalization.CultureInfo.GetCultureInfo("es-CR"));

    private static ExcepcionNegocio ReservaNoExiste() => new(TipoError.NoEncontrado, "La reservación no existe.");
}
