using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Reservas;
using Hotel.LogicaNegocio.Facturacion;

namespace Hotel.LogicaNegocio.Cotizaciones;

//Módulo COTIZACIONES (migración 012). Una cotización es una propuesta de precio: NO bloquea habitaciones ni
//garantiza disponibilidad. Convertirla usa el proceso normal de reservación (verifica disponibilidad y tarifas
//vigentes, bloqueo temporal de MIN_EXPIRA_PENDIENTE minutos y anticipo PCT_ANTICIPO)

//Entrada

public sealed record LineaCotizacion(
    [Range(1, int.MaxValue, ErrorMessage = "Elija el tipo de habitación.")] int IdTipoHabitacion,
    [Range(1, 20, ErrorMessage = "De 1 a 20 habitaciones por línea.")] byte Cantidad,
    [Range(1, 8, ErrorMessage = "Al menos un adulto por habitación.")] byte Adultos,
    [Range(0, 7)] byte Ninos = 0);

public sealed record ServicioCotizacion(
    [Range(1, int.MaxValue, ErrorMessage = "Elija el servicio.")] int IdProducto,
    [Range(1, 500, ErrorMessage = "La cantidad debe estar entre 1 y 500.")] short Cantidad);

//IdCliente (registrado) o NombreCliente + contacto (prospecto)
public sealed record DatosCotizacion(
    DateOnly FechaEntrada,
    [FechaPosterior(nameof(FechaEntrada))] DateOnly FechaSalida,
    [Required, MinLength(1, ErrorMessage = "Agregue al menos un tipo de habitación."), MaxLength(20)] List<LineaCotizacion> Habitaciones,
    int? IdCliente = null,
    [StringLength(160)] string? NombreCliente = null,
    [StringLength(30), TelefonoContacto] string? Telefono = null,
    [CorreoContacto, StringLength(150)] string? Correo = null,
    [MaxLength(30)] List<ServicioCotizacion>? Servicios = null,
    [StringLength(30)] string? CodigoDescuento = null,
    [StringLength(500)] string? Observaciones = null);

public sealed record SolicitudRechazoCotizacion([Required(ErrorMessage = "Indique el motivo."), StringLength(300)] string Motivo);

public sealed record SolicitudConversion(
    int? IdCliente = null,
    [RegularExpression("^(RECEPCION|WEB|APP)$", ErrorMessage = "Canal: RECEPCION, WEB o APP.")] string Canal = "RECEPCION",
    int? VersionPoliticaAceptada = null, bool AceptaPolitica = false, SolicitudPreferenciaFactura? Facturacion = null);

public sealed class FiltroCotizaciones : FiltroPaginado
{
    [RegularExpression("^(PENDIENTE|ACEPTADA|RECHAZADA|VENCIDA)$")] public string? Estado { get; init; }
    [StringLength(60)] public string? Texto { get; init; }
    public DateOnly? Desde { get; init; }
    public DateOnly? Hasta { get; init; }
}

//Salida

public sealed class PanelCotizaciones
{
    public int Creadas { get; init; }
    public int Pendientes { get; init; }
    public int Aceptadas { get; init; }
    public int Vencidas { get; init; }
    public int Rechazadas { get; init; }
    public int CreadasEsteMes { get; init; }
}

//Número | Cliente | Fecha | Total | Estado (EstadoVigente incluye VENCIDA)
public sealed class CotizacionResumen
{
    public int TotalFilas { get; init; }
    public int IdCotizacion { get; init; }
    public string CodigoCotizacion { get; init; } = "";
    public int? IdCliente { get; init; }
    public string NombreCliente { get; init; } = "";
    public string? Telefono { get; init; }
    public string? Correo { get; init; }
    public DateTime FechaCreacion { get; init; }
    public DateTime FechaEntrada { get; init; }
    public DateTime FechaSalida { get; init; }
    public decimal Total { get; init; }
    public decimal Anticipo { get; init; }
    public string Estado { get; init; } = "";
    public string EstadoVigente { get; init; } = "";
    public DateTime FechaVencimiento { get; init; }
    public int? IdReserva { get; init; }
    public string? CodigoReserva { get; init; }
    public string CreadoPor { get; init; } = "";
}

//Montos del cálculo (también el encabezado del detalle)
public sealed class TotalesCotizacion
{
    public int IdCotizacion { get; init; }
    public string? CodigoCotizacion { get; init; }
    public int? IdCliente { get; init; }
    public string? NombreCliente { get; init; }
    public string? Telefono { get; init; }
    public string? Correo { get; init; }
    public DateTime? FechaEntrada { get; init; }
    public DateTime? FechaSalida { get; init; }
    public int Noches { get; init; }
    public int Adultos { get; init; }
    public int Ninos { get; init; }
    public int Habitaciones { get; init; }
    public decimal Subtotal { get; init; }
    public string? Descuento { get; init; }
    public decimal MontoDescuento { get; init; }
    public decimal SubtotalServicios { get; init; }
    public decimal CargoServicio { get; init; }
    public decimal MontoImpuesto { get; init; }
    public decimal Total { get; init; }
    public decimal PorcentajeAnticipo { get; init; }
    public decimal Anticipo { get; init; }
    public string? Estado { get; init; }
    public string? EstadoVigente { get; init; }
    public DateTime FechaVencimiento { get; init; }
    public int? IdReserva { get; init; }
    public string? CodigoReserva { get; init; }
    public string? Observaciones { get; init; }
    public string? MotivoRechazo { get; init; }
    public string? CreadoPor { get; init; }
    public DateTime? FechaCreacion { get; init; }
    public DateTime? FechaModificacion { get; init; }
}

//DisponiblesAhora es solo informativo: la cotización no reserva ni garantiza disponibilidad
public sealed class LineaCotizacionDto
{
    public int IdTipoHabitacion { get; init; }
    public string TipoHabitacion { get; init; } = "";
    public byte Cantidad { get; init; }
    public byte Adultos { get; init; }
    public byte Ninos { get; init; }
    public short Noches { get; init; }
    public decimal PrecioNochePromedio { get; init; }
    public decimal Subtotal { get; init; }
    public int DisponiblesAhora { get; init; }
}

public sealed class ServicioCotizacionDto
{
    public int IdProducto { get; init; }
    public string Producto { get; init; } = "";
    public short Cantidad { get; init; }
    public decimal PrecioUnitario { get; init; }
    public decimal Subtotal { get; init; }
}

public sealed record CotizacionDetalle(TotalesCotizacion Cotizacion, List<LineaCotizacionDto> Habitaciones,
                                       List<ServicioCotizacionDto> Servicios);

public interface IRepositorioCotizaciones
{
    Task<PanelCotizaciones> PanelAsync(int idUsuario, CancellationToken ct);
    Task<List<CotizacionResumen>> ListarAsync(FiltroCotizaciones f, int idUsuario, CancellationToken ct);
    Task<CotizacionDetalle?> ObtenerAsync(int idCotizacion, int idUsuario, CancellationToken ct);
    Task<CotizacionDetalle> CalcularAsync(DatosCotizacion d, string habitacionesJson, string? serviciosJson, int idUsuario, CancellationToken ct);
    Task<int> GuardarAsync(int? idCotizacion, DatosCotizacion d, string habitacionesJson, string? serviciosJson, int idUsuario, CancellationToken ct);
    Task RechazarAsync(int idCotizacion, string motivo, int idUsuario, CancellationToken ct);
    Task<int> ConvertirAsync(int idCotizacion, SolicitudConversion s, int idUsuario, CancellationToken ct);
}

public sealed class ServicioCotizaciones(IRepositorioCotizaciones repo, IRepositorioReservas reservas, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelCotizaciones> PanelAsync(CancellationToken ct) => repo.PanelAsync(IdUsuario, ct);

    public async Task<ResultadoPaginado<CotizacionResumen>> ListarAsync(FiltroCotizaciones f, CancellationToken ct) =>
        ResultadoPaginado<CotizacionResumen>.Desde(await repo.ListarAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public async Task<CotizacionDetalle> ObtenerAsync(int idCotizacion, CancellationToken ct) =>
        await repo.ObtenerAsync(idCotizacion, IdUsuario, ct) ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La cotización no existe.");

    //"El sistema calcula el precio": mismo cálculo que al guardar, sin guardar nada
    public Task<CotizacionDetalle> CalcularAsync(DatosCotizacion d, CancellationToken ct) =>
        repo.CalcularAsync(d, Habitaciones(d), Servicios(d), IdUsuario, ct);

    public async Task<CotizacionDetalle> CrearAsync(DatosCotizacion d, CancellationToken ct) =>
        await ObtenerAsync(await repo.GuardarAsync(null, d, Habitaciones(d), Servicios(d), IdUsuario, ct), ct);

    //Editar recalcula con los precios vigentes y renueva la vigencia
    public async Task<CotizacionDetalle> ActualizarAsync(int idCotizacion, DatosCotizacion d, CancellationToken ct) =>
        await ObtenerAsync(await repo.GuardarAsync(idCotizacion, d, Habitaciones(d), Servicios(d), IdUsuario, ct), ct);

    public async Task<CotizacionDetalle> RechazarAsync(int idCotizacion, SolicitudRechazoCotizacion s, CancellationToken ct)
    {
        await repo.RechazarAsync(idCotizacion, s.Motivo.Trim(), IdUsuario, ct);
        return await ObtenerAsync(idCotizacion, ct);
    }

    //Devuelve la reservación creada (PENDIENTE hasta pagar el anticipo)
    public async Task<ReservaDetalle> ConvertirAsync(int idCotizacion, SolicitudConversion s, CancellationToken ct)
    {
        var idReserva = await repo.ConvertirAsync(idCotizacion, s, IdUsuario, ct);
        return await reservas.ObtenerDetalleAsync(idReserva, ct)
               ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La reservación no existe.");
    }

    private static string Habitaciones(DatosCotizacion d) =>
        JsonSerializer.Serialize(d.Habitaciones.Select(h => new { h.IdTipoHabitacion, h.Cantidad, h.Adultos, h.Ninos }));

    private static string? Servicios(DatosCotizacion d) =>
        d.Servicios is { Count: > 0 } s ? JsonSerializer.Serialize(s.Select(x => new { x.IdProducto, x.Cantidad })) : null;
}
