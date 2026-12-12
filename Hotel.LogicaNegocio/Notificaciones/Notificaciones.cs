using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Notificaciones;

public sealed class FiltroNotificaciones
{
    [RegularExpression("^(TODAS|SIN_LEER|HOY|AYER|IMPORTANTES|LEIDAS|FUTURAS)$")] public string Vista { get; init; } = "TODAS";
    [RegularExpression("^(IMPORTANTE|MEDIA|NO_IMPORTANTE)$")] public string? Prioridad { get; init; }
    [StringLength(30)] public string? Tipo { get; init; }
    [StringLength(50)] public string? Departamento { get; init; }
    public DateOnly? Fecha { get; init; }
    [Range(1, 100000)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 20;
}
public sealed class NotificacionDto
{
    public long IdNotificacion { get; init; }
    public string Tipo { get; init; } = "";
    public string Prioridad { get; init; } = "";
    public string Titulo { get; init; } = "";
    public string Descripcion { get; init; } = "";
    public string Departamento { get; init; } = "";
    public string Ruta { get; init; } = "";
    public DateTime FechaCreacionUtc { get; init; }
    public DateTime? FechaProgramadaUtc { get; init; }
    public DateTime? FechaCancelacionUtc { get; init; }
    public DateTime? FechaLecturaUtc { get; init; }
    public DateTime FechaCalendario { get; init; }
    public bool Disponible { get; init; }
    public int TotalRegistros { get; init; }
}
public sealed class ResumenNotificaciones
{
    public int SinLeer { get; init; }
    public int Hoy { get; init; }
    public int Ayer { get; init; }
    public int Importantes { get; init; }
    public int Leidas { get; init; }
    public long UltimoId { get; init; }
    public int Huella { get; init; }
    public List<ContadorModulo> Modulos { get; set; } = [];
}
public sealed record ContadorModulo(string Modulo, int Cantidad);
public sealed record DiaNotificaciones(DateTime Fecha, int Cantidad, int Importantes, int Programadas);
public sealed record EstadoEntregaNotificaciones(ResumenNotificaciones Resumen, string RevisionCocina, string RevisionRecepcion = "");
public sealed record SolicitudLectura([Range(1, long.MaxValue)] long Hasta);
public sealed record SolicitudRecordatorio(
    Guid Clave,
    [Required, StringLength(160, MinimumLength = 1)] string Titulo,
    [Required, StringLength(600, MinimumLength = 1)] string Descripcion,
    [Required, RegularExpression("^(IMPORTANTE|MEDIA|NO_IMPORTANTE)$")] string Prioridad,
    DateTimeOffset FechaProgramadaUtc) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Clave == Guid.Empty) yield return new("Indique una clave de operación válida.", [nameof(Clave)]);
        if (string.IsNullOrWhiteSpace(Titulo) || string.IsNullOrWhiteSpace(Descripcion)) yield return new("Complete título y descripción.");
        if (FechaProgramadaUtc <= DateTimeOffset.UtcNow || FechaProgramadaUtc > DateTimeOffset.UtcNow.AddYears(2))
            yield return new("Programe el recordatorio dentro de los próximos dos años.", [nameof(FechaProgramadaUtc)]);
    }
}
public interface IRepositorioNotificaciones
{
    Task<List<NotificacionDto>> ListarAsync(int usuario, FiltroNotificaciones filtro, CancellationToken ct);
    Task<ResumenNotificaciones> ResumenAsync(int usuario, CancellationToken ct);
    Task<List<DiaNotificaciones>> CalendarioAsync(int usuario, DateOnly mes, CancellationToken ct);
    Task LeerAsync(int usuario, long? id, long? hasta, CancellationToken ct);
    Task<long> CrearRecordatorioAsync(int usuario, SolicitudRecordatorio solicitud, CancellationToken ct);
    Task CancelarRecordatorioAsync(int usuario, long id, CancellationToken ct);
    Task ProgramarAsync(CancellationToken ct);
    Task<EstadoEntregaNotificaciones> EstadoEntregaAsync(int usuario, CancellationToken ct);
}
public sealed class ServicioNotificaciones(IRepositorioNotificaciones repo, IUsuarioActual actual)
{
    private int Usuario => actual.IdUsuario ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Inicie sesión para consultar sus notificaciones.");
    public Task<List<NotificacionDto>> ListarAsync(FiltroNotificaciones f, CancellationToken ct) => repo.ListarAsync(Usuario, f, ct);
    public Task<ResumenNotificaciones> ResumenAsync(CancellationToken ct) => repo.ResumenAsync(Usuario, ct);
    public Task<EstadoEntregaNotificaciones> EstadoEntregaAsync(CancellationToken ct) => repo.EstadoEntregaAsync(Usuario, ct);
    public Task<List<DiaNotificaciones>> CalendarioAsync(DateOnly mes, CancellationToken ct) => repo.CalendarioAsync(Usuario, mes, ct);
    public Task LeerAsync(long? id, long? hasta, CancellationToken ct) => repo.LeerAsync(Usuario, id, hasta, ct);
    public Task<long> CrearRecordatorioAsync(SolicitudRecordatorio s, CancellationToken ct) => repo.CrearRecordatorioAsync(Usuario, s, ct);
    public Task CancelarRecordatorioAsync(long id, CancellationToken ct) => repo.CancelarRecordatorioAsync(Usuario, id, ct);
}
