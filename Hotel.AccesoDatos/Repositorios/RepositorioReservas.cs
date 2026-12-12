using Hotel.LogicaNegocio.Validaciones;
using System.Data;
using Dapper;
using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Facturacion;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Cumple rol_api: escribe en res.* solo con procedimientos (excepto res.Huesped) y lee por EF sin tocar seg.*
public sealed class RepositorioReservas(HotelDbContext db, EjecutorSp sp) : IRepositorioReservas
{
    //Disponibilidad y creación

    public async Task<List<FilaDisponibilidad>> BuscarDisponibilidadAsync(DateOnly entrada, DateOnly salida, byte personas,
                                                                          int? idTipoHabitacion, CancellationToken ct) =>
        (await sp.ConsultarAsync<FilaDisponibilidad>("res.sp_BuscarDisponibilidad", new
        {
            FechaEntrada = entrada,
            FechaSalida = salida,
            Personas = personas,
            IdTipoHabitacion = idTipoHabitacion
        }, ct)).ToList();

    public async Task<int> CrearAsync(int idCliente, DateOnly entrada, DateOnly salida, string canal, string habitacionesJson,
                                      string? codigoDescuento, string? observaciones, int idUsuario, int? versionPoliticaAceptada, bool aceptaPolitica, CancellationToken ct,
                                      SolicitudPreferenciaFactura? facturacion = null)
    {
        var parametros = new DynamicParameters(new
        {
            IdCliente = idCliente,
            FechaEntrada = entrada,
            FechaSalida = salida,
            Canal = canal,
            Habitaciones = habitacionesJson,
            CodigoDescuento = codigoDescuento,
            Observaciones = observaciones,
            IdUsuario = idUsuario,
            VersionPoliticaAceptada = versionPoliticaAceptada,
            AceptaPolitica = aceptaPolitica,
            ModalidadComprobante = facturacion?.Modalidad ?? "NORMAL",
            IdPerfilFiscal = facturacion?.IdPerfilFiscal
        });
        parametros.Add("IdReserva", dbType: DbType.Int32, direction: ParameterDirection.Output);
        await sp.EjecutarAsync("res.sp_CrearReserva", parametros, ct);
        return parametros.Get<int>("IdReserva");
    }

    //Consultas

    public Task<ReservaDetalle?> ObtenerDetalleAsync(int idReserva, CancellationToken ct) =>
        db.Reserva.AsNoTracking().AsSplitQuery()
            .Where(r => r.IdReserva == idReserva)
            .Select(r => new ReservaDetalle(
                r.IdReserva, r.CodigoReserva!, r.Estado, r.Canal,
                new ClienteReserva(r.IdCliente,
                    r.IdClienteNavigation.IdClienteNavigation.Nombre + " " + r.IdClienteNavigation.IdClienteNavigation.Apellidos,
                    r.IdClienteNavigation.IdClienteNavigation.TipoIdentificacion,
                    r.IdClienteNavigation.IdClienteNavigation.Identificacion,
                    r.IdClienteNavigation.IdClienteNavigation.Correo,
                    r.IdClienteNavigation.IdClienteNavigation.Telefono,
                    r.IdClienteNavigation.EsFrecuente),
                r.FechaEntrada, r.FechaSalida, EF.Functions.DateDiffDay(r.FechaEntrada, r.FechaSalida),
                r.IdDescuentoNavigation == null ? null : r.IdDescuentoNavigation.Nombre,
                r.Subtotal, r.MontoDescuento, r.MontoImpuesto, r.Total,
                r.PorcentajeAnticipo, r.AnticipoRequerido, r.MontoPagado,
                r.Estado == "CANCELADA" || r.Estado == "NO_SHOW" || r.Estado == "EXPIRADA" ? 0 : r.SaldoAnticipo ?? 0,
                r.Estado == "CANCELADA" || r.Estado == "NO_SHOW" || r.Estado == "EXPIRADA" ? 0 : r.SaldoTotal ?? 0,
                r.FechaExpiracion, r.Observaciones, r.FechaCreacion,
                r.ReservaHabitacion
                    .OrderBy(l => l.IdReservaHabitacion)
                    .Select(l => new LineaReservaDto(
                        l.IdReservaHabitacion, l.IdHabitacion, l.IdHabitacionNavigation.Codigo,
                        l.IdHabitacionNavigation.IdTipoHabitacionNavigation.Nombre,
                        l.FechaDesde, l.FechaHasta, l.Adultos, l.Ninos, l.PersonasExtra ?? 0, l.Noches ?? 0,
                        l.PrecioNoche, l.MontoTotal, l.Estado, l.MotivoCambio,
                        l.Huesped.OrderBy(h => h.IdHuesped)
                            .Select(h => new HuespedDto(h.IdHuesped, h.NombreCompleto, h.TipoIdentificacion, h.Identificacion, h.EsMenor))
                            .ToList()))
                    .ToList(),
                r.Abono
                    .OrderBy(a => a.Numero)
                    .Select(a => new AbonoDto(a.Numero, a.Concepto, a.MontoProgramado, a.MontoPagado, a.SaldoPendiente ?? 0,
                                              a.FechaLimite, a.Estado, a.FechaPago))
                    .ToList(),
                r.Pago
                    .OrderBy(p => p.Fecha).ThenBy(p => p.IdPago)
                    .Select(p => new PagoDto(p.IdPago, p.TipoMovimiento, p.Metodo, p.Monto, p.Referencia, p.Anulado, p.Fecha,
                                             p.MotivoAnulacion, p.FechaAnulacion))
                    .ToList(),
                r.Cancelacion == null ? null : new CancelacionDto(
                    r.Cancelacion.FechaCancelacion, r.Cancelacion.HorasAntelacion, r.Cancelacion.PorcentajeAplicado,
                    r.Cancelacion.EraClienteFrecuente, r.Cancelacion.MontoPagado, r.Cancelacion.MontoRetenido,
                    r.Cancelacion.MontoReembolso, r.Cancelacion.Motivo)) { Operacion = db.EstadosOperativos.FirstOrDefault(o => o.IdReserva == r.IdReserva) })
            .FirstOrDefaultAsync(ct);

    public Task<int?> ObtenerClienteDeReservaAsync(int idReserva, CancellationToken ct) =>
        db.Reserva.AsNoTracking()
            .Where(r => r.IdReserva == idReserva)
            .Select(r => (int?)r.IdCliente)
            .FirstOrDefaultAsync(ct);

    public Task<bool> LineaPerteneceAsync(int idReserva, int idReservaHabitacion, CancellationToken ct) =>
        db.ReservaHabitacion.AnyAsync(l => l.IdReservaHabitacion == idReservaHabitacion && l.IdReserva == idReserva, ct);

    public async Task<PaginaReservas> ListarAsync(FiltroReservas f, CancellationToken ct)
    {
        var consulta = db.Reserva.AsNoTracking();
        if (!string.IsNullOrWhiteSpace(f.Estado))
        {
            var estado = f.Estado.Trim().ToUpperInvariant();
            consulta = consulta.Where(r => r.Estado == estado);
        }
        //Estadías que tocan el rango: entran antes de que termine y salen después de que empieza
        if (f.Desde is { } desde) consulta = consulta.Where(r => r.FechaSalida > desde);
        if (f.Hasta is { } hasta) consulta = consulta.Where(r => r.FechaEntrada <= hasta);
        if (f.IdCliente is { } idCliente) consulta = consulta.Where(r => r.IdCliente == idCliente);
        if (!string.IsNullOrWhiteSpace(f.Texto))
        {
            var texto = f.Texto.Trim();
            consulta = consulta.Where(r =>
                r.CodigoReserva!.Contains(texto)
                || (r.IdClienteNavigation.IdClienteNavigation.Nombre + " " + r.IdClienteNavigation.IdClienteNavigation.Apellidos).Contains(texto)
                || r.IdClienteNavigation.IdClienteNavigation.Identificacion.Contains(texto));
        }

        var total = await consulta.CountAsync(ct);
        var items = await consulta
            .OrderByDescending(r => r.FechaEntrada).ThenByDescending(r => r.IdReserva)
            .Skip((f.Pagina - 1) * f.Tamano).Take(f.Tamano)
            .Select(r => new ReservaResumen(
                r.IdReserva, r.CodigoReserva!, r.Estado, r.Canal, r.IdCliente,
                r.IdClienteNavigation.IdClienteNavigation.Nombre + " " + r.IdClienteNavigation.IdClienteNavigation.Apellidos,
                r.FechaEntrada, r.FechaSalida,
                //La última habitación de cada cadena de cambios: las líneas que ninguna otra reemplazó
                r.ReservaHabitacion
                    .Where(l => !l.InverseIdReservaHabitacionOrigenNavigation.Any())
                    .Select(l => l.IdHabitacionNavigation.Codigo)
                    .Distinct()
                    .ToList(),
                r.Total, r.MontoPagado, r.Estado == "CANCELADA" || r.Estado == "NO_SHOW" || r.Estado == "EXPIRADA" ? 0 : r.SaldoTotal ?? 0, r.FechaExpiracion, r.FechaCreacion) { Operacion = db.EstadosOperativos.FirstOrDefault(o => o.IdReserva == r.IdReserva) })
            .ToListAsync(ct);

        return new PaginaReservas(total, f.Pagina, f.Tamano, items);
    }

    //Cambios (todo por procedimiento)

    public Task AplicarDescuentoAsync(int idReserva, int? idDescuento, string? codigo, int? idUsuario, int? idClienteSolicitante,
                                      CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_AplicarDescuento", new
        {
            IdReserva = idReserva,
            IdDescuento = idDescuento,
            CodigoDescuento = codigo,
            IdUsuario = idUsuario,
            IdClienteSolicitante = idClienteSolicitante
        }, ct);

    public Task RegistrarPagoAsync(int idReserva, SolicitudPago pago, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_RegistrarPago", new
        {
            IdReserva = idReserva,
            pago.TipoMovimiento,
            pago.Metodo,
            pago.Monto,
            pago.Referencia,
            IdUsuario = idUsuario
        }, ct);

    public Task<bool> PagoPerteneceAsync(int idReserva, int idPago, CancellationToken ct) =>
        db.Pago.AnyAsync(p => p.IdPago == idPago && p.IdReserva == idReserva, ct);

    //Exige FACTURACION:A dentro del SP; trg_Pago_Procesar recalcula lo pagado y el plan de abonos
    public Task AnularPagoAsync(int idPago, string motivo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_AnularPago", new { IdPago = idPago, Motivo = motivo, IdUsuario = idUsuario }, ct);

    public Task ModificarOcupacionAsync(int idReservaHabitacion, byte adultos, byte ninos, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_ModificarHuespedes", new
        {
            IdReservaHabitacion = idReservaHabitacion,
            Adultos = adultos,
            Ninos = ninos,
            IdUsuario = idUsuario
        }, ct);

    public Task CambiarHabitacionAsync(int idReservaHabitacion, SolicitudCambioHabitacion c, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("res.sp_CambiarHabitacion", new
        {
            IdReservaHabitacion = idReservaHabitacion,
            c.IdHabitacionNueva,
            c.Adultos,
            c.Ninos,
            c.Motivo,
            IdUsuario = idUsuario
        }, ct);

    //Huéspedes (rol_api tiene INSERT/UPDATE directo en res.Huesped)

    public async Task<int> AgregarHuespedAsync(int idReservaHabitacion, DatosHuesped d, CancellationToken ct)
    {
        var huesped = new Huesped { IdReservaHabitacion = idReservaHabitacion };
        Copiar(d, huesped);
        db.Huesped.Add(huesped);
        await db.SaveChangesAsync(ct);
        return huesped.IdHuesped;
    }

    public async Task<bool> ActualizarHuespedAsync(int idReservaHabitacion, int idHuesped, DatosHuesped d, CancellationToken ct)
    {
        var huesped = await db.Huesped.FirstOrDefaultAsync(h => h.IdHuesped == idHuesped && h.IdReservaHabitacion == idReservaHabitacion, ct);
        if (huesped is null) return false;
        Copiar(d, huesped);
        await db.SaveChangesAsync(ct);
        return true;
    }

    //Cancelación

    public async Task<PoliticaCancelacionVigente> PoliticaVigenteAsync(CancellationToken ct) =>
        await sp.ConsultarUnoAsync<PoliticaCancelacionVigente>("res.sp_PoliticaCancelacionActual", null, ct)
        ?? throw new InvalidOperationException("La política vigente no está configurada.");

    public Task<CondicionesPoliticaReserva?> CondicionesPoliticaAsync(int idReserva, CancellationToken ct) =>
        sp.ConsultarUnoAsync<CondicionesPoliticaReserva>("res.sp_CondicionesPoliticaReserva", new { IdReserva = idReserva }, ct);

    public Task<PreferenciaFacturaReservaDto?> PreferenciaFacturacionAsync(int idReserva, CancellationToken ct) =>
        sp.ConsultarUnoAsync<PreferenciaFacturaReservaDto>("fac.sp_PreferenciaReserva", new { IdReserva = idReserva }, ct);

    public Task<DevolucionCancelacionDto?> ObtenerDevolucionAsync(int idReserva, CancellationToken ct) =>
        sp.ConsultarUnoAsync<DevolucionCancelacionDto>("res.sp_ConsultarDevolucionCancelacion", new { IdReserva = idReserva }, ct);

    public async Task<DevolucionCancelacionDto> ProcesarDevolucionAsync(int idReserva, SolicitudProcesoDevolucion s, int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<DevolucionCancelacionDto>("res.sp_ProcesarDevolucionCancelacion",
            new { IdReserva = idReserva, IdUsuario = idUsuario, s.Monto, s.Motivo, s.Estado }, ct)
        ?? throw new InvalidOperationException("El procesamiento no devolvió el estado de devolución.");

    public Task<CalculoCancelacion?> SimularCancelacionAsync(int idReserva, CancellationToken ct) =>
        sp.ConsultarUnoAsync<CalculoCancelacion>("res.sp_SimularCancelacion", new { IdReserva = idReserva }, ct);

    //Registra cancelación, devolución pendiente y factura de penalización en una transacción.
    public Task<CalculoCancelacion?> CancelarAsync(int idReserva, string motivo, string metodoReembolso, int? idUsuario,
                                                   int? idClienteSolicitante, CancellationToken ct) =>
        sp.ConsultarUnoAsync<CalculoCancelacion>("res.sp_CancelarReserva", new
        {
            IdReserva = idReserva,
            Motivo = motivo,
            IdUsuario = idUsuario,
            IdClienteSolicitante = idClienteSolicitante,
            MetodoReembolso = metodoReembolso
        }, ct);

    public async Task<List<(string NuevoEstado, int Cantidad)>> EjecutarMantenimientoAsync(CancellationToken ct) =>
        (await sp.ConsultarAsync<(string NuevoEstado, int Cantidad)>("res.sp_MantenimientoReservas", new { Silencioso = false }, ct))
        .ToList();

    private static void Copiar(DatosHuesped d, Huesped h)
    {
        h.NombreCompleto = DatosEntrada.Texto(d.NombreCompleto);
        h.TipoIdentificacion = d.TipoIdentificacion;
        h.Identificacion = string.IsNullOrWhiteSpace(d.Identificacion) ? null : DatosEntrada.Identificacion(d.Identificacion);
        h.EsMenor = d.EsMenor;
    }
}
