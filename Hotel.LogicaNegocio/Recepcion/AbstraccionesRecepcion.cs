namespace Hotel.LogicaNegocio.Recepcion;

//Check-in, check-out y tarjetas SOLO por procedimientos hab.* (rol_api no tiene UPDATE sobre res.Reserva ni hab.TarjetaHabitacion);
//el panel se lee por EF sobre res, hab y dbo.Persona
public interface IRepositorioRecepcion
{
    Task<PanelRecepcion> ObtenerPanelAsync(DateOnly? fecha, CancellationToken ct);
    Task NoShowAsync(int idReserva, string motivo, int idUsuario, CancellationToken ct, decimal? montoPagadoEsperado = null, decimal? porcentajeEsperado = null);

    Task CheckInAsync(int idReserva, int idUsuario, CancellationToken ct);
    Task<ResultadoCheckOut?> CheckOutAsync(int idReserva, int idUsuario, CancellationToken ct);

    Task<List<TarjetaDto>> ListarTarjetasAsync(int idReserva, CancellationToken ct);
    Task<int> EmitirTarjetaAsync(int idReservaHabitacion, byte[] tokenHash, string codigoTarjeta, int idUsuario, CancellationToken ct);
    Task<TarjetaDto?> ObtenerTarjetaAsync(int idTarjeta, CancellationToken ct);
    Task RevocarTarjetaAsync(int idTarjeta, int idUsuario, CancellationToken ct);
    Task<ResultadoAcceso> ValidarAccesoAsync(byte[] tokenHash, int idHabitacion, string medio, CancellationToken ct);
}
