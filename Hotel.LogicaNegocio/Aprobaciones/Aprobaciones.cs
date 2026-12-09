using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using System.Text.Json.Serialization;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Aprobaciones;

//Módulo APROBACIONES (migración 012). Solo el Jefe General aprueba o rechaza (lo exige adm.sp_ResolverSolicitud);
//al aprobar, la operación se ejecuta en la misma transacción y nunca dos veces. Si quien registra la operación
//ya es el Jefe General, queda aprobada por él en el acto

//Entrada

public sealed record SolicitudResolucion([Required(ErrorMessage = "Indique el motivo de la decisión."), StringLength(500)] string Motivo);

public sealed record SolicitudRetiro([StringLength(500)] string? Motivo = null);

public sealed record SolicitudExcepcion(
    [Required(ErrorMessage = "Describa la excepción."), StringLength(300)] string Resumen,
    [Required(ErrorMessage = "Indique el motivo."), StringLength(500)] string Motivo);

public sealed record SolicitudDescuentoExtraordinario(
    [Required, RegularExpression("^(PORCENTAJE|MONTO)$", ErrorMessage = "Tipo: PORCENTAJE o MONTO.")] string Tipo,
    [Range(typeof(decimal), "0.01", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "El valor debe ser mayor a cero.")] decimal Valor,
    [Required(ErrorMessage = "Indique el motivo."), StringLength(500)] string Motivo,
    [RegularExpression("^(HOSPEDAJE|TODO|SERVICIO_HABITACION)$")] string AplicaA = "HOSPEDAJE");

public sealed record SolicitudCancelacionExcepcional(
    [Range(typeof(decimal), "0", "100", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "El porcentaje debe estar entre 0 y 100.")] decimal PorcentajePenalizacion,
    [Required(ErrorMessage = "Indique el motivo."), StringLength(500)] string Motivo);

public sealed record SolicitudDevolucionExcepcional(
    [Range(typeof(decimal), "0.01", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "El monto debe ser mayor a cero.")] decimal Monto,
    [Required, RegularExpression("^(SINPE|TRANSFERENCIA|TARJETA|EFECTIVO)$",
        ErrorMessage = "Método: SINPE, TRANSFERENCIA, TARJETA o EFECTIVO.")] string Metodo,
    [Required(ErrorMessage = "Indique el motivo."), StringLength(500)] string Motivo);

public sealed class FiltroSolicitudes : FiltroPaginado
{
    public string? Estado { get; init; }        // PENDIENTE,APROBADA,RECHAZADA,CANCELADA (uno o varios)
    public string? Tipo { get; init; }
    public DateOnly? Desde { get; init; }
    public DateOnly? Hasta { get; init; }
}

//Salida

public sealed class PanelAprobaciones
{
    public int Pendientes { get; init; }
    public int Aprobadas { get; init; }
    public int Rechazadas { get; init; }
    public int Canceladas { get; init; }
    public int ResueltasHoy { get; init; }
}

//Solicitud | Empleado | Tipo | Fecha | Estado (+ quién resolvió, cuándo y por qué)
public sealed class SolicitudAprobacionDto
{
    public int TotalFilas { get; init; }
    public int IdSolicitud { get; init; }
    public string CodigoSolicitud { get; init; } = "";
    public string Tipo { get; init; } = "";
    public string Entidad { get; init; } = "";
    public int? IdEntidad { get; init; }
    public string? Referencia { get; init; }
    public string Resumen { get; init; } = "";
    public string Motivo { get; init; } = "";
    public string Estado { get; init; } = "";
    public int SolicitadoPor { get; init; }
    public string Solicitante { get; init; } = "";
    public DateTime FechaSolicitud { get; init; }
    public int? ResueltoPor { get; init; }
    public string? Resolutor { get; init; }
    public DateTime? FechaResolucion { get; init; }
    public string? MotivoResolucion { get; init; }
    public DateTime? FechaEjecucion { get; init; }
    public string? ResultadoEjecucion { get; init; }
    [JsonIgnore] public string? Datos { get; init; }

    //Datos de la operación como JSON (no como texto) en el detalle
    public JsonElement? Operacion => Datos is null ? null : JsonDocument.Parse(Datos).RootElement.Clone();
}

public interface IRepositorioAprobaciones
{
    Task<PanelAprobaciones> PanelAsync(int idUsuario, CancellationToken ct);
    Task<List<SolicitudAprobacionDto>> ListarAsync(FiltroSolicitudes f, bool soloPropias, int idUsuario, CancellationToken ct);
    Task<SolicitudAprobacionDto?> ObtenerAsync(int idSolicitud, int idUsuario, CancellationToken ct);
    Task ResolverAsync(int idSolicitud, bool aprobar, string motivo, int idUsuario, CancellationToken ct);
    Task CancelarAsync(int idSolicitud, string? motivo, int idUsuario, CancellationToken ct);
    Task<int> SolicitarExcepcionAsync(SolicitudExcepcion s, int idUsuario, CancellationToken ct);
    Task<int> SolicitarDescuentoAsync(int idReserva, SolicitudDescuentoExtraordinario s, int idUsuario, CancellationToken ct);
    Task<int> SolicitarCancelacionAsync(int idReserva, SolicitudCancelacionExcepcional s, int idUsuario, CancellationToken ct);
    Task<int> SolicitarDevolucionAsync(int idReserva, SolicitudDevolucionExcepcional s, int idUsuario, CancellationToken ct);

    //Devuelven null cuando el cambio se puede guardar directamente (no supera el 15 %, no cambia o lo hace el Jefe General)
    Task<int?> SolicitarCambioSalarioAsync(int idEmpleado, string tipoSalario, decimal monto, string? motivo, int idUsuario, CancellationToken ct);
    Task<int?> SolicitarCambioTarifaAsync(int idTipoHabitacion, decimal precioNoche, decimal precioPersonaExtra, string? motivo,
                                          int idUsuario, CancellationToken ct);
    Task<int?> SolicitarCambioPrecioAsync(int idProducto, decimal precio, string? motivo, int idUsuario, CancellationToken ct);
}

public sealed class ServicioAprobaciones(IRepositorioAprobaciones repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelAprobaciones> PanelAsync(CancellationToken ct) => repo.PanelAsync(IdUsuario, ct);

    //Sin APROBACIONES:V la BD devuelve solo las del usuario
    public async Task<ResultadoPaginado<SolicitudAprobacionDto>> ListarAsync(FiltroSolicitudes f, bool soloPropias, CancellationToken ct) =>
        ResultadoPaginado<SolicitudAprobacionDto>.Desde(await repo.ListarAsync(f, soloPropias, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public async Task<SolicitudAprobacionDto> ObtenerAsync(int idSolicitud, CancellationToken ct) =>
        await repo.ObtenerAsync(idSolicitud, IdUsuario, ct) ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La solicitud de aprobación no existe.");

    public async Task<SolicitudAprobacionDto> ResolverAsync(int idSolicitud, bool aprobar, SolicitudResolucion s, CancellationToken ct)
    {
        await repo.ResolverAsync(idSolicitud, aprobar, s.Motivo.Trim(), IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<SolicitudAprobacionDto> CancelarAsync(int idSolicitud, SolicitudRetiro s, CancellationToken ct)
    {
        await repo.CancelarAsync(idSolicitud, s.Motivo?.Trim(), IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<SolicitudAprobacionDto> SolicitarExcepcionAsync(SolicitudExcepcion s, CancellationToken ct) =>
        await ObtenerAsync(await repo.SolicitarExcepcionAsync(s, IdUsuario, ct), ct);

    public async Task<SolicitudAprobacionDto> SolicitarDescuentoAsync(int idReserva, SolicitudDescuentoExtraordinario s, CancellationToken ct) =>
        await ObtenerAsync(await repo.SolicitarDescuentoAsync(idReserva, s, IdUsuario, ct), ct);

    public async Task<SolicitudAprobacionDto> SolicitarCancelacionAsync(int idReserva, SolicitudCancelacionExcepcional s, CancellationToken ct) =>
        await ObtenerAsync(await repo.SolicitarCancelacionAsync(idReserva, s, IdUsuario, ct), ct);

    public async Task<SolicitudAprobacionDto> SolicitarDevolucionAsync(int idReserva, SolicitudDevolucionExcepcional s, CancellationToken ct) =>
        await ObtenerAsync(await repo.SolicitarDevolucionAsync(idReserva, s, IdUsuario, ct), ct);

    //Mensaje común cuando un cambio hecho en otro módulo queda pendiente del Jefe General
    public static ExcepcionNegocio Pendiente(int idSolicitud, string queCambio) =>
        ExcepcionNegocio.PendienteDeAprobacion(idSolicitud,
            $"{queCambio} requiere aprobación del Jefe General: se creó la solicitud APR-{idSolicitud:D6}. " +
            "Los demás datos se guardaron; ese valor cambiará cuando la solicitud se apruebe.");
}
