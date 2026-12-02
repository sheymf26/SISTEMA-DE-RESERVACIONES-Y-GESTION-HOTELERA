using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.Dominio.Entidades;
using Hotel.LogicaNegocio.Recepcion;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Cumple rol_api: cambios por hab.sp_CheckIn/CheckOut/EmitirTarjeta/RevocarTarjeta/ValidarAcceso; lecturas por EF sin tocar seg.*
public sealed class RepositorioRecepcion(HotelDbContext db, EjecutorSp sp) : IRepositorioRecepcion
{
    public async Task<PanelRecepcion> ObtenerPanelAsync(DateOnly fecha, CancellationToken ct)
    {
        var llegadas = await ListarEstadiasAsync(r => (r.Estado == "PENDIENTE" || r.Estado == "CONFIRMADA") && r.FechaEntrada == fecha, ct);
        var salidas = await ListarEstadiasAsync(r => r.Estado == "CHECKIN" && r.FechaSalida <= fecha, ct);
        var hospedados = await ListarEstadiasAsync(r => r.Estado == "CHECKIN", ct);
        return new PanelRecepcion(fecha, llegadas, salidas, hospedados);
    }

    private Task<List<EstadiaResumen>> ListarEstadiasAsync(System.Linq.Expressions.Expression<Func<Reserva, bool>> condicion,
                                                         CancellationToken ct) =>
        db.Reserva.AsNoTracking().AsSplitQuery()
            .Where(condicion)
            .OrderBy(r => r.FechaEntrada).ThenBy(r => r.IdReserva)
            .Select(r => new EstadiaResumen(
                r.IdReserva, r.CodigoReserva!, r.Estado, r.IdCliente,
                r.IdClienteNavigation.IdClienteNavigation.Nombre + " " + r.IdClienteNavigation.IdClienteNavigation.Apellidos,
                r.IdClienteNavigation.IdClienteNavigation.Telefono,
                r.FechaEntrada, r.FechaSalida,
                r.ReservaHabitacion
                    .Where(l => l.Estado == "ACTIVA")
                    .OrderBy(l => l.IdReservaHabitacion)
                    .Select(l => new HabitacionEstadia(l.IdReservaHabitacion, l.IdHabitacion, l.IdHabitacionNavigation.Codigo,
                                                       l.IdHabitacionNavigation.Estado, l.Adultos, l.Ninos))
                    .ToList(),
                r.Total, r.MontoPagado, r.SaldoTotal ?? 0))
            .ToListAsync(ct);

    //hab.sp_CheckIn devuelve las líneas; el servicio responde con el detalle completo de la reservación
    public Task CheckInAsync(int idReserva, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_CheckIn", new { IdReserva = idReserva, IdUsuario = idUsuario }, ct);

    //Finaliza las líneas, recalcula, emite la factura de la estadía, libera habitaciones (LIMPIEZA) y vence las tarjetas
    public Task<ResultadoCheckOut?> CheckOutAsync(int idReserva, int idUsuario, CancellationToken ct) =>
        sp.ConsultarUnoAsync<ResultadoCheckOut>("hab.sp_CheckOut", new { IdReserva = idReserva, IdUsuario = idUsuario }, ct);

    //Tarjetas

    public Task<List<TarjetaDto>> ListarTarjetasAsync(int idReserva, CancellationToken ct) =>
        db.TarjetaHabitacion.AsNoTracking()
            .Where(t => t.IdReservaHabitacionNavigation.IdReserva == idReserva)
            .OrderBy(t => t.IdTarjeta)
            .Select(t => new TarjetaDto(t.IdTarjeta, t.IdReservaHabitacion, t.IdHabitacionNavigation.Codigo, t.CodigoTarjeta,
                                        t.Estado, t.ValidaDesde, t.ValidaHasta, t.FechaEmision, t.FechaRevocacion))
            .ToListAsync(ct);

    public async Task<int> EmitirTarjetaAsync(int idReservaHabitacion, byte[] tokenHash, string codigoTarjeta, int idUsuario,
                                              CancellationToken ct) =>
        await sp.ConsultarUnoAsync<int>("hab.sp_EmitirTarjeta", new
        {
            IdReservaHabitacion = idReservaHabitacion,
            TokenQRHash = tokenHash,
            CodigoTarjeta = codigoTarjeta,
            IdUsuario = idUsuario
        }, ct);

    public Task<TarjetaDto?> ObtenerTarjetaAsync(int idTarjeta, CancellationToken ct) =>
        db.TarjetaHabitacion.AsNoTracking()
            .Where(t => t.IdTarjeta == idTarjeta)
            .Select(t => new TarjetaDto(t.IdTarjeta, t.IdReservaHabitacion, t.IdHabitacionNavigation.Codigo, t.CodigoTarjeta,
                                        t.Estado, t.ValidaDesde, t.ValidaHasta, t.FechaEmision, t.FechaRevocacion))
            .FirstOrDefaultAsync(ct);

    public Task RevocarTarjetaAsync(int idTarjeta, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_RevocarTarjeta", new { IdTarjeta = idTarjeta, IdUsuario = idUsuario }, ct);

    public async Task<ResultadoAcceso> ValidarAccesoAsync(byte[] tokenHash, int idHabitacion, string medio, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<ResultadoAcceso>("hab.sp_ValidarAcceso",
            new { TokenQRHash = tokenHash, IdHabitacion = idHabitacion, Medio = medio }, ct)
        ?? new ResultadoAcceso { Permitido = false, Mensaje = "Tarjeta desconocida" };
}
