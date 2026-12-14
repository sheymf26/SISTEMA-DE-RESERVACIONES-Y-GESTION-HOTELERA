using Hotel.AccesoDatos.Contexto;
using Hotel.AccesoDatos.Procedimientos;
using Hotel.LogicaNegocio.Reservas;
using Microsoft.EntityFrameworkCore;

namespace Hotel.AccesoDatos.Repositorios;

//Migración 019: escrituras por hab.sp_*LlaveCliente y hab.sp_*VehiculoReserva (cada uno valida que la reservación sea del cliente);
//las llaves se leen por EF de hab.TarjetaHabitacion filtrando por el código APP-
public sealed class RepositorioEstadiaCliente(HotelDbContext db, EjecutorSp sp) : IRepositorioEstadiaCliente
{
    public async Task<List<LlaveHabitacionDto>?> ListarLlavesAsync(int idReserva, int idCliente, CancellationToken ct)
    {
        if (!await db.Reserva.AsNoTracking().AnyAsync(r => r.IdReserva == idReserva && r.IdCliente == idCliente, ct))
            return null;
        var ahora = DateTime.Now;
        return await db.ReservaHabitacion.AsNoTracking()
            .Where(l => l.IdReserva == idReserva && l.Estado == "ACTIVA")
            .OrderBy(l => l.FechaDesde).ThenBy(l => l.IdReservaHabitacion)
            .Select(l => new
            {
                l.IdReservaHabitacion, Habitacion = l.IdHabitacionNavigation.Codigo, l.FechaDesde, l.FechaHasta,
                Llave = l.TarjetaHabitacion
                    .Where(t => t.Estado == "ACTIVA" && t.CodigoTarjeta.StartsWith("APP-") && t.ValidaHasta > ahora)
                    .OrderByDescending(t => t.IdTarjeta)
                    .Select(t => new { t.IdTarjeta, t.CodigoTarjeta, t.ValidaHasta })
                    .FirstOrDefault()
            })
            .Select(x => new LlaveHabitacionDto(x.IdReservaHabitacion, x.Habitacion, x.FechaDesde, x.FechaHasta,
                                                x.Llave == null ? null : x.Llave.IdTarjeta,
                                                x.Llave == null ? null : x.Llave.CodigoTarjeta,
                                                x.Llave == null ? null : x.Llave.ValidaHasta))
            .ToListAsync(ct);
    }

    public async Task<int> EmitirLlaveAsync(int idReservaHabitacion, byte[] tokenHash, string codigo, int idUsuario, CancellationToken ct) =>
        await sp.ConsultarUnoAsync<int>("hab.sp_EmitirLlaveCliente", new
        {
            IdReservaHabitacion = idReservaHabitacion, TokenQRHash = tokenHash, CodigoTarjeta = codigo, IdUsuario = idUsuario
        }, ct);

    public Task RevocarLlaveAsync(int idTarjeta, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_RevocarLlaveCliente", new { IdTarjeta = idTarjeta, IdUsuario = idUsuario }, ct);

    public async Task<List<VehiculoReservaDto>> ListarVehiculosAsync(int idReserva, int idUsuario, CancellationToken ct) =>
        (await sp.ConsultarAsync<VehiculoReservaDto>("hab.sp_ListarVehiculosReserva", new { IdReserva = idReserva, IdUsuario = idUsuario }, ct)).ToList();

    public Task RegistrarVehiculoAsync(int idReserva, SolicitudVehiculo s, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_RegistrarVehiculoReserva",
            new { IdReserva = idReserva, s.Placa, s.TipoVehiculo, s.Descripcion, IdUsuario = idUsuario }, ct);

    public Task EliminarVehiculoAsync(int idVehiculo, int idUsuario, CancellationToken ct) =>
        sp.EjecutarAsync("hab.sp_EliminarVehiculoReserva", new { IdVehiculo = idVehiculo, IdUsuario = idUsuario }, ct);
}
