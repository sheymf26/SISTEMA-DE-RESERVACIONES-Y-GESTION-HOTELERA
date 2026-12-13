using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.LogicaNegocio.Reservas;

//App de huéspedes (migración 019): llave digital del titular y vehículo anunciado antes de llegar.
//La propiedad de la reservación se vuelve a comprobar en cada procedimiento (IdCliente = IdUsuario)

//Una habitación activa de la reservación y, si existe, la llave de la app vigente (sin el token: solo se entrega al emitirla)
public sealed record LlaveHabitacionDto(int IdReservaHabitacion, string Habitacion, DateOnly FechaDesde, DateOnly FechaHasta,
                                        int? IdTarjeta, string? CodigoTarjeta, DateTime? ValidaHasta);

//El token va en el QR; la BD solo guarda su SHA-256, por eso se muestra una única vez
public sealed record LlaveEmitida(int IdTarjeta, int IdReservaHabitacion, string Habitacion, string CodigoTarjeta,
                                  string Token, DateTime ValidaHasta);

public sealed record SolicitudVehiculo(
    [Required(ErrorMessage = "Indique la placa."), StringLength(20)] string Placa,
    [Required, RegularExpression("^(AUTOMOVIL|MOTOCICLETA|MICROBUS|PICKUP|OTRO)$",
        ErrorMessage = "Tipo de vehículo: AUTOMOVIL, MOTOCICLETA, MICROBUS, PICKUP u OTRO.")] string TipoVehiculo,
    [StringLength(60)] string? Descripcion = null);

//Espacio, Zona y FechaEntrada solo vienen si el vehículo ya está dentro del parqueo
public sealed class VehiculoReservaDto
{
    public int IdVehiculo { get; init; }
    public string Placa { get; init; } = "";
    public string TipoVehiculo { get; init; } = "";
    public string? Descripcion { get; init; }
    public DateTime FechaRegistro { get; init; }
    public string? Espacio { get; init; }
    public string? Zona { get; init; }
    public DateTime? FechaEntrada { get; init; }
}

public interface IRepositorioEstadiaCliente
{
    //null si la reservación no existe o es de otro cliente
    Task<List<LlaveHabitacionDto>?> ListarLlavesAsync(int idReserva, int idCliente, CancellationToken ct);
    Task<int> EmitirLlaveAsync(int idReservaHabitacion, byte[] tokenHash, string codigo, int idUsuario, CancellationToken ct);
    Task RevocarLlaveAsync(int idTarjeta, int idUsuario, CancellationToken ct);
    Task<List<VehiculoReservaDto>> ListarVehiculosAsync(int idReserva, int idUsuario, CancellationToken ct);
    Task RegistrarVehiculoAsync(int idReserva, SolicitudVehiculo s, int idUsuario, CancellationToken ct);
    Task EliminarVehiculoAsync(int idVehiculo, int idUsuario, CancellationToken ct);
}

public sealed class ServicioEstadiaCliente(IRepositorioEstadiaCliente repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public async Task<List<LlaveHabitacionDto>> ListarLlavesAsync(int idReserva, CancellationToken ct) =>
        await repo.ListarLlavesAsync(idReserva, IdUsuario, ct)
        ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La reservación no existe.");

    //Emitir otra revoca la anterior (cambio de teléfono); la BD exige check-in activo y la habitación de hoy
    public async Task<LlaveEmitida> EmitirLlaveAsync(int idReserva, int idLinea, CancellationToken ct)
    {
        var linea = (await ListarLlavesAsync(idReserva, ct)).FirstOrDefault(l => l.IdReservaHabitacion == idLinea)
                    ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La habitación no pertenece a la reservación.");
        var (token, hash) = TokenAleatorio.Generar();
        var idTarjeta = await repo.EmitirLlaveAsync(idLinea, hash, "APP-" + TokenAleatorio.Codigo(10), IdUsuario, ct);
        var emitida = (await ListarLlavesAsync(idReserva, ct)).FirstOrDefault(l => l.IdTarjeta == idTarjeta)
                      ?? throw new InvalidOperationException("hab.sp_EmitirLlaveCliente no dejó la llave registrada.");
        return new LlaveEmitida(idTarjeta, linea.IdReservaHabitacion, linea.Habitacion, emitida.CodigoTarjeta!, token, emitida.ValidaHasta!.Value);
    }

    public async Task RevocarLlaveAsync(int idReserva, int idTarjeta, CancellationToken ct)
    {
        if (!(await ListarLlavesAsync(idReserva, ct)).Any(l => l.IdTarjeta == idTarjeta))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "La llave digital no existe o ya no está activa.");
        await repo.RevocarLlaveAsync(idTarjeta, IdUsuario, ct);
    }

    public Task<List<VehiculoReservaDto>> ListarVehiculosAsync(int idReserva, CancellationToken ct) =>
        repo.ListarVehiculosAsync(idReserva, IdUsuario, ct);

    public async Task<List<VehiculoReservaDto>> RegistrarVehiculoAsync(int idReserva, SolicitudVehiculo s, CancellationToken ct)
    {
        await repo.RegistrarVehiculoAsync(idReserva, s with { Descripcion = string.IsNullOrWhiteSpace(s.Descripcion) ? null : s.Descripcion.Trim() },
                                          IdUsuario, ct);
        return await ListarVehiculosAsync(idReserva, ct);
    }

    public async Task<List<VehiculoReservaDto>> EliminarVehiculoAsync(int idReserva, int idVehiculo, CancellationToken ct)
    {
        if (!(await ListarVehiculosAsync(idReserva, ct)).Any(v => v.IdVehiculo == idVehiculo))
            throw new ExcepcionNegocio(TipoError.NoEncontrado, "El vehículo no está registrado en la reservación.");
        await repo.EliminarVehiculoAsync(idVehiculo, IdUsuario, ct);
        return await ListarVehiculosAsync(idReserva, ct);
    }
}
