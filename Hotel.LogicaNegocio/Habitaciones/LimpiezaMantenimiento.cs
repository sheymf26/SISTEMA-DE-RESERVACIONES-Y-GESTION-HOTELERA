using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Habitaciones;

//Módulos LIMPIEZA y MANTENIMIENTO (migración 012). El check-out deja la habitación en LIMPIEZA; la camarista
//la inicia y la finaliza. Un daño genera una solicitud de mantenimiento; FUERA_SERVICIO no se ofrece para
//reservar hasta que alguien con MANTENIMIENTO:A autorice de nuevo su disponibilidad. Las reglas están en hab.sp_*

//Entrada

public sealed record SolicitudFinLimpieza([StringLength(300)] string? Observaciones = null);

public sealed class FiltroLimpieza : FiltroPaginado
{
    [RegularExpression("^(PENDIENTE|EN_LIMPIEZA|LIMPIA|MANTENIMIENTO)$",
        ErrorMessage = "Estado: PENDIENTE, EN_LIMPIEZA, LIMPIA o MANTENIMIENTO.")] public string? Estado { get; init; }
    public int? IdEdificio { get; init; }
    public FiltroLimpieza() => Tamano = 100;
}

//IdHabitacion o Ubicacion (áreas comunes). FueraDeServicio solo para habitaciones. IdTecnico exige MANTENIMIENTO:E
public sealed record SolicitudReporteMantenimiento(
    [Required(ErrorMessage = "Describa el problema."), StringLength(500)] string Descripcion,
    int? IdHabitacion = null,
    [StringLength(100)] string? Ubicacion = null,
    [RegularExpression("^(BAJA|MEDIA|ALTA|URGENTE)$", ErrorMessage = "Prioridad: BAJA, MEDIA, ALTA o URGENTE.")] string Prioridad = "MEDIA",
    bool FueraDeServicio = false,
    int? IdTecnico = null);

public sealed record SolicitudTecnico([Range(1, int.MaxValue, ErrorMessage = "Elija el técnico.")] int IdTecnico);

public sealed record SolicitudTexto([Required(ErrorMessage = "Escriba el texto."), StringLength(500)] string Texto);

public sealed class FiltroMantenimiento : FiltroPaginado
{
    public string? Estado { get; init; }                     // uno o varios separados por coma
    [RegularExpression("^(BAJA|MEDIA|ALTA|URGENTE)$")] public string? Prioridad { get; init; }
    public int? IdHabitacion { get; init; }
    public bool SoloAsignadasAMi { get; init; }
}

//Salida

public sealed class PanelLimpieza
{
    public int Pendientes { get; init; }
    public int EnLimpieza { get; init; }
    public int LimpiasHoy { get; init; }
    public int RequierenMantenimiento { get; init; }
}

//Habitación | Piso | Estado de limpieza | Empleado
public sealed class LimpiezaHabitacionDto
{
    public int TotalFilas { get; init; }
    public int IdHabitacion { get; init; }
    public string Habitacion { get; init; } = "";
    public byte Piso { get; init; }
    public int IdEdificio { get; init; }
    public string Edificio { get; init; } = "";
    public string EstadoHabitacion { get; init; } = "";
    public string EstadoLimpieza { get; init; } = "";
    public int? IdLimpieza { get; init; }
    public int? IdEmpleado { get; init; }
    public string? Empleado { get; init; }
    public DateTime? FechaInicio { get; init; }
    public DateTime? FechaFin { get; init; }
    public int SolicitudesAbiertas { get; init; }
}

public sealed class RegistroLimpiezaDto
{
    public int IdLimpieza { get; init; }
    public string Estado { get; init; } = "";
    public DateTime FechaInicio { get; init; }
    public DateTime? FechaFin { get; init; }
    public string? Observaciones { get; init; }
    public string Empleado { get; init; } = "";
    public string? FinalizadaPor { get; init; }
}

public sealed class EstadoHabitacionDto
{
    public int IdHabitacion { get; init; }
    public string Codigo { get; init; } = "";
    public string Estado { get; init; } = "";
}

public sealed class PanelMantenimiento
{
    public int Pendientes { get; init; }
    public int EnProceso { get; init; }
    public int Finalizadas30Dias { get; init; }
    public int Urgentes { get; init; }
    public int HabitacionesFueraServicio { get; init; }
    public int HabitacionesEnMantenimiento { get; init; }
}

//Solicitud | Ubicación | Problema | Prioridad | Estado
public sealed class SolicitudMantenimientoDto
{
    public int TotalFilas { get; init; }
    public int IdSolicitud { get; init; }
    public string CodigoSolicitud { get; init; } = "";
    public int? IdHabitacion { get; init; }
    public string? Habitacion { get; init; }
    public string Ubicacion { get; init; } = "";
    public string Descripcion { get; init; } = "";
    public string Prioridad { get; init; } = "";
    public string Estado { get; init; } = "";
    public bool FueraDeServicio { get; init; }
    public string? EstadoHabitacion { get; init; }
    public int? IdTecnico { get; init; }
    public string? Tecnico { get; init; }
    public string ReportadoPor { get; init; } = "";
    public DateTime FechaReporte { get; init; }
    public DateTime? FechaInicio { get; init; }
    public DateTime? FechaFin { get; init; }
    public int? IdSolicitudOrigen { get; init; }
    public string? ResultadoFinal { get; init; }
    public string? CodigoSolicitudOrigen { get; init; }
}

public sealed class NotaMantenimientoDto
{
    public int IdNota { get; init; }
    public string Texto { get; init; } = "";
    public DateTime Fecha { get; init; }
    public string Usuario { get; init; } = "";
}

public sealed record DetalleSolicitudMantenimiento(SolicitudMantenimientoDto Solicitud, List<NotaMantenimientoDto> Observaciones);

public sealed class TecnicoMantenimientoDto
{
    public int IdEmpleado { get; init; }
    public string Nombre { get; init; } = "";
    public int SolicitudesAbiertas { get; init; }
}

public interface IRepositorioLimpiezaMantenimiento
{
    Task<PanelLimpieza> PanelLimpiezaAsync(int idUsuario, CancellationToken ct);
    Task<List<LimpiezaHabitacionDto>> ListarLimpiezaAsync(FiltroLimpieza f, int idUsuario, CancellationToken ct);
    Task IniciarLimpiezaAsync(int idHabitacion, int idUsuario, CancellationToken ct);
    Task<EstadoHabitacionDto?> FinalizarLimpiezaAsync(int idHabitacion, string? observaciones, int idUsuario, CancellationToken ct);
    Task<List<RegistroLimpiezaDto>> HistorialLimpiezaAsync(int idHabitacion, int idUsuario, CancellationToken ct);

    Task<PanelMantenimiento> PanelMantenimientoAsync(int idUsuario, CancellationToken ct);
    Task<List<SolicitudMantenimientoDto>> ListarSolicitudesAsync(FiltroMantenimiento f, int idUsuario, CancellationToken ct);
    Task<DetalleSolicitudMantenimiento?> ObtenerSolicitudAsync(int idSolicitud, int idUsuario, CancellationToken ct);
    Task<int> ReportarAsync(SolicitudReporteMantenimiento s, int? idSolicitudOrigen, int idUsuario, CancellationToken ct);
    Task AsignarTecnicoAsync(int idSolicitud, int idTecnico, int idUsuario, CancellationToken ct);
    Task IniciarReparacionAsync(int idSolicitud, int idUsuario, CancellationToken ct);
    Task RegistrarNotaAsync(int idSolicitud, string texto, int idUsuario, CancellationToken ct);
    Task FinalizarReparacionAsync(int idSolicitud, string resultado, int idUsuario, CancellationToken ct);
    Task CancelarSolicitudAsync(int idSolicitud, string motivo, int idUsuario, CancellationToken ct);
    Task AutorizarDisponibilidadAsync(int idHabitacion, int idUsuario, CancellationToken ct);
    Task<List<TecnicoMantenimientoDto>> ListarTecnicosAsync(int idUsuario, CancellationToken ct);
}

public sealed class ServicioLimpieza(IRepositorioLimpiezaMantenimiento repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelLimpieza> PanelAsync(CancellationToken ct) => repo.PanelLimpiezaAsync(IdUsuario, ct);

    public async Task<ResultadoPaginado<LimpiezaHabitacionDto>> ListarAsync(FiltroLimpieza f, CancellationToken ct) =>
        ResultadoPaginado<LimpiezaHabitacionDto>.Desde(await repo.ListarLimpiezaAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public Task IniciarAsync(int idHabitacion, CancellationToken ct) => repo.IniciarLimpiezaAsync(idHabitacion, IdUsuario, ct);

    //Devuelve el estado final: DISPONIBLE, o MANTENIMIENTO / FUERA_SERVICIO si tiene daños pendientes
    public async Task<EstadoHabitacionDto> FinalizarAsync(int idHabitacion, SolicitudFinLimpieza s, CancellationToken ct) =>
        await repo.FinalizarLimpiezaAsync(idHabitacion, s.Observaciones, IdUsuario, ct)
        ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La habitación no existe.");

    public Task<List<RegistroLimpiezaDto>> HistorialAsync(int idHabitacion, CancellationToken ct) =>
        repo.HistorialLimpiezaAsync(idHabitacion, IdUsuario, ct);
}

public sealed class ServicioMantenimiento(IRepositorioLimpiezaMantenimiento repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelMantenimiento> PanelAsync(CancellationToken ct) => repo.PanelMantenimientoAsync(IdUsuario, ct);

    public async Task<ResultadoPaginado<SolicitudMantenimientoDto>> ListarAsync(FiltroMantenimiento f, CancellationToken ct) =>
        ResultadoPaginado<SolicitudMantenimientoDto>.Desde(await repo.ListarSolicitudesAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public async Task<DetalleSolicitudMantenimiento> ObtenerAsync(int idSolicitud, CancellationToken ct) =>
        await repo.ObtenerSolicitudAsync(idSolicitud, IdUsuario, ct) ?? throw SolicitudNoExiste();

    //Reportar problema (camarista, recepción o mantenimiento). Con idSolicitudOrigen es un problema adicional
    public async Task<DetalleSolicitudMantenimiento> ReportarAsync(SolicitudReporteMantenimiento s, int? idSolicitudOrigen, CancellationToken ct)
    {
        var id = await repo.ReportarAsync(s, idSolicitudOrigen, IdUsuario, ct);
        return await ObtenerAsync(id, ct);
    }

    public async Task<DetalleSolicitudMantenimiento> AsignarTecnicoAsync(int idSolicitud, SolicitudTecnico s, CancellationToken ct)
    {
        await repo.AsignarTecnicoAsync(idSolicitud, s.IdTecnico, IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<DetalleSolicitudMantenimiento> IniciarAsync(int idSolicitud, CancellationToken ct)
    {
        await repo.IniciarReparacionAsync(idSolicitud, IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<DetalleSolicitudMantenimiento> RegistrarNotaAsync(int idSolicitud, SolicitudTexto s, CancellationToken ct)
    {
        await repo.RegistrarNotaAsync(idSolicitud, s.Texto, IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<DetalleSolicitudMantenimiento> FinalizarAsync(int idSolicitud, SolicitudTexto s, CancellationToken ct)
    {
        await repo.FinalizarReparacionAsync(idSolicitud, s.Texto, IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public async Task<DetalleSolicitudMantenimiento> CancelarAsync(int idSolicitud, SolicitudTexto s, CancellationToken ct)
    {
        await repo.CancelarSolicitudAsync(idSolicitud, s.Texto, IdUsuario, ct);
        return await ObtenerAsync(idSolicitud, ct);
    }

    public Task AutorizarDisponibilidadAsync(int idHabitacion, CancellationToken ct) =>
        repo.AutorizarDisponibilidadAsync(idHabitacion, IdUsuario, ct);

    public Task<List<TecnicoMantenimientoDto>> ListarTecnicosAsync(CancellationToken ct) => repo.ListarTecnicosAsync(IdUsuario, ct);

    private static ExcepcionNegocio SolicitudNoExiste() => new(TipoError.NoEncontrado, "La solicitud de mantenimiento no existe.");
}
