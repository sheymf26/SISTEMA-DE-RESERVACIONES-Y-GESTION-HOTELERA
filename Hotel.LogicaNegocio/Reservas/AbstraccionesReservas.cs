using Hotel.LogicaNegocio.Seguridad;
using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.LogicaNegocio.Reservas;

//Escrituras de reservas SOLO por procedimientos res.* (rol_api no tiene INSERT/UPDATE sobre esas tablas,
//salvo res.Huesped); las lecturas pueden ir por EF sobre res, hab y dbo.Persona (nunca seg)
public interface IRepositorioReservas
{
    Task<List<FilaDisponibilidad>> BuscarDisponibilidadAsync(DateOnly entrada, DateOnly salida, byte personas, int? idTipoHabitacion, CancellationToken ct);
    Task<int> CrearAsync(int idCliente, DateOnly entrada, DateOnly salida, string canal, string habitacionesJson,
                         string? codigoDescuento, string? observaciones, int idUsuario, int? versionPoliticaAceptada, bool aceptaPolitica, CancellationToken ct,
                         SolicitudPreferenciaFactura? facturacion = null);

    Task<ReservaDetalle?> ObtenerDetalleAsync(int idReserva, CancellationToken ct);
    Task<int?> ObtenerClienteDeReservaAsync(int idReserva, CancellationToken ct);
    Task<bool> LineaPerteneceAsync(int idReserva, int idReservaHabitacion, CancellationToken ct);
    Task<PaginaReservas> ListarAsync(FiltroReservas filtro, CancellationToken ct);

    Task AplicarDescuentoAsync(int idReserva, int? idDescuento, string? codigo, int? idUsuario, int? idClienteSolicitante, CancellationToken ct);
    Task RegistrarPagoAsync(int idReserva, SolicitudPago pago, int idUsuario, CancellationToken ct);
    Task<bool> PagoPerteneceAsync(int idReserva, int idPago, CancellationToken ct);
    Task AnularPagoAsync(int idPago, string motivo, int idUsuario, CancellationToken ct);
    Task ModificarOcupacionAsync(int idReservaHabitacion, byte adultos, byte ninos, int idUsuario, CancellationToken ct);
    Task CambiarHabitacionAsync(int idReservaHabitacion, SolicitudCambioHabitacion cambio, int idUsuario, CancellationToken ct);

    Task<int> AgregarHuespedAsync(int idReservaHabitacion, DatosHuesped datos, CancellationToken ct);
    Task<bool> ActualizarHuespedAsync(int idReservaHabitacion, int idHuesped, DatosHuesped datos, CancellationToken ct);

    Task<CalculoCancelacion?> SimularCancelacionAsync(int idReserva, CancellationToken ct);
    Task<PoliticaCancelacionVigente> PoliticaVigenteAsync(CancellationToken ct);
    Task<CondicionesPoliticaReserva?> CondicionesPoliticaAsync(int idReserva, CancellationToken ct);
    Task<PreferenciaFacturaReservaDto?> PreferenciaFacturacionAsync(int idReserva, CancellationToken ct);
    Task<DevolucionCancelacionDto?> ObtenerDevolucionAsync(int idReserva, CancellationToken ct);
    Task<DevolucionCancelacionDto> ProcesarDevolucionAsync(int idReserva, SolicitudProcesoDevolucion s, int idUsuario, CancellationToken ct);
    Task<CalculoCancelacion?> CancelarAsync(int idReserva, string motivo, string metodoReembolso, int? idUsuario,
                                            int? idClienteSolicitante, CancellationToken ct);

    //res.sp_MantenimientoReservas: expira pendientes y abonos vencidos; no confirma ausencias (018). Devuelve (estado, cantidad)
    Task<List<(string NuevoEstado, int Cantidad)>> EjecutarMantenimientoAsync(CancellationToken ct);
}

public interface IRepositorioClientes
{
    Task<List<ClienteDto>> BuscarAsync(string? texto, int maximo, CancellationToken ct);
    Task<ClienteDto?> ObtenerAsync(int idCliente, CancellationToken ct);
    Task<int> RegistrarAsync(DatosPersona persona, CancellationToken ct);
    Task<bool> ActualizarContactoAsync(int idCliente, DatosContacto datos, CancellationToken ct);
}

public interface IRepositorioDescuentos
{
    Task<List<DescuentoDto>> ListarAsync(bool incluirInactivos, CancellationToken ct);
    Task<int> CrearAsync(DatosDescuento datos, CancellationToken ct);
    Task<bool> ActualizarAsync(int idDescuento, DatosDescuento datos, CancellationToken ct);
    Task<bool> CambiarEstadoAsync(int idDescuento, bool activo, CancellationToken ct);
    Task<List<PoliticaCancelacionDto>> ListarPoliticasAsync(CancellationToken ct);
}
