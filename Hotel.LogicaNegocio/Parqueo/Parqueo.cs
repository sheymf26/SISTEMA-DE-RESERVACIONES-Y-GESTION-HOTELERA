using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Parqueo;

//Módulo PARQUEO (migración 012). El precio va incluido en la tarifa de la habitación: aquí no hay cobros.
//Espacio ocupado, vehículo repetido, tipo de espacio y horario los valida la BD (hab.sp_*Parqueo)

//Entrada

public sealed record DatosEspacioParqueo(
    [Required(ErrorMessage = "Indique el código del espacio."), StringLength(10),
     RegularExpression("^[A-Za-z0-9-]+$", ErrorMessage = "El código solo admite letras, números y guiones.")] string Codigo,
    [StringLength(40)] string? Zona = null,
    [RegularExpression("^(GENERAL|MOTOCICLETA|PREFERENCIAL)$", ErrorMessage = "Tipo: GENERAL, MOTOCICLETA o PREFERENCIAL.")] string Tipo = "GENERAL",
    bool Activo = true);

public sealed record SolicitudEntradaParqueo(
    [Range(1, int.MaxValue, ErrorMessage = "Elija el espacio.")] int IdEspacio,
    [Range(1, int.MaxValue, ErrorMessage = "Indique la reservación del huésped.")] int IdReserva,
    [Required(ErrorMessage = "Indique la placa."), StringLength(20)] string Placa,
    [Required, RegularExpression("^(AUTOMOVIL|MOTOCICLETA|MICROBUS|PICKUP|OTRO)$",
        ErrorMessage = "Tipo de vehículo: AUTOMOVIL, MOTOCICLETA, MICROBUS, PICKUP u OTRO.")] string TipoVehiculo,
    [StringLength(300)] string? Observaciones = null);

public sealed record SolicitudSalidaParqueo([StringLength(300)] string? Observaciones = null);

public sealed record SolicitudReasignarEspacio([Range(1, int.MaxValue, ErrorMessage = "Elija el espacio.")] int IdEspacio);

public sealed record SolicitudIncidenteParqueo(
    [Required, RegularExpression("^(DANO|ROBO|ACCIDENTE|OBSTRUCCION|OTRO)$",
        ErrorMessage = "Tipo: DANO, ROBO, ACCIDENTE, OBSTRUCCION u OTRO.")] string Tipo,
    [Required(ErrorMessage = "Describa el incidente."), StringLength(500)] string Descripcion,
    int? IdEspacio = null,
    int? IdEstancia = null);

public sealed class FiltroEspaciosParqueo
{
    public bool SoloDisponibles { get; init; }
    public bool IncluirInactivos { get; init; }
}

public sealed class FiltroHistorialParqueo : FiltroPaginado
{
    public DateOnly? Desde { get; init; }
    public DateOnly? Hasta { get; init; }
    [StringLength(20)] public string? Placa { get; init; }
    public int? IdReserva { get; init; }
}

public sealed class FiltroIncidentesParqueo : FiltroPaginado
{
    public DateOnly? Desde { get; init; }
    public DateOnly? Hasta { get; init; }
}

//Salida (filas de los procedimientos)

public sealed class PanelParqueo
{
    public int TotalEspacios { get; init; }
    public int Ocupados { get; init; }
    public int Disponibles { get; init; }
    public int VehiculosEstacionados { get; init; }
    public int IncidentesHoy { get; init; }
}

//Espacio | Placa | Huésped | Habitación | Entrada | Estado (DISPONIBLE, OCUPADO, INACTIVO)
public sealed class EspacioParqueoDto
{
    public int IdEspacio { get; init; }
    public string Codigo { get; init; } = "";
    public string? Zona { get; init; }
    public string Tipo { get; init; } = "";
    public bool Activo { get; init; }
    public string Estado { get; init; } = "";
    public int? IdEstancia { get; init; }
    public string? Placa { get; init; }
    public string? TipoVehiculo { get; init; }
    public DateTime? FechaEntrada { get; init; }
    public string? Observaciones { get; init; }
    public int? IdReserva { get; init; }
    public string? CodigoReserva { get; init; }
    public string? EstadoReserva { get; init; }
    public string? Huesped { get; init; }
    public string? Habitaciones { get; init; }
}

public sealed class EstanciaParqueoDto
{
    public int TotalFilas { get; init; }
    public int IdEstancia { get; init; }
    public int IdEspacio { get; init; }
    public string Espacio { get; init; } = "";
    public string Placa { get; init; } = "";
    public string TipoVehiculo { get; init; } = "";
    public DateTime FechaEntrada { get; init; }
    public DateTime? FechaSalida { get; init; }
    public string? Observaciones { get; init; }
    public int IdReserva { get; init; }
    public string CodigoReserva { get; init; } = "";
    public string Huesped { get; init; } = "";
    public string RegistradoPor { get; init; } = "";
    public string? SalidaRegistradaPor { get; init; }
}

public sealed class IncidenteParqueoDto
{
    public int TotalFilas { get; init; }
    public int IdIncidente { get; init; }
    public int IdEspacio { get; init; }
    public string Espacio { get; init; } = "";
    public int? IdEstancia { get; init; }
    public string? Placa { get; init; }
    public string Tipo { get; init; } = "";
    public string Descripcion { get; init; } = "";
    public DateTime FechaIncidente { get; init; }
    public string RegistradoPor { get; init; } = "";
}

//Reservaciones confirmadas o en estadía para asociar el vehículo
public sealed class ReservaParqueoDto
{
    public int IdReserva { get; init; }
    public string CodigoReserva { get; init; } = "";
    public string Estado { get; init; } = "";
    public DateTime FechaEntrada { get; init; }
    public DateTime FechaSalida { get; init; }
    public string Huesped { get; init; } = "";
    public string? Habitaciones { get; init; }
    public int VehiculosDentro { get; init; }
    public string? VehiculosAnunciados { get; init; } // 019: placas que el titular registró en la app
}

public interface IRepositorioParqueo
{
    Task<PanelParqueo> PanelAsync(int idUsuario, CancellationToken ct);
    Task<List<EspacioParqueoDto>> ListarEspaciosAsync(int idUsuario, bool soloDisponibles, bool incluirInactivos, CancellationToken ct);
    Task<int> GuardarEspacioAsync(int? idEspacio, DatosEspacioParqueo datos, int idUsuario, CancellationToken ct);
    Task<int> RegistrarEntradaAsync(SolicitudEntradaParqueo s, int idUsuario, CancellationToken ct);
    Task RegistrarSalidaAsync(int idEstancia, string? observaciones, int idUsuario, CancellationToken ct);
    Task ReasignarEspacioAsync(int idEstancia, int idEspacio, int idUsuario, CancellationToken ct);
    Task<int> ReportarIncidenteAsync(SolicitudIncidenteParqueo s, int idUsuario, CancellationToken ct);
    Task<List<EstanciaParqueoDto>> HistorialAsync(FiltroHistorialParqueo f, int idUsuario, CancellationToken ct);
    Task<List<IncidenteParqueoDto>> IncidentesAsync(FiltroIncidentesParqueo f, int idUsuario, CancellationToken ct);
    Task<List<ReservaParqueoDto>> BuscarReservasAsync(string? texto, int idUsuario, CancellationToken ct);
}

public sealed class ServicioParqueo(IRepositorioParqueo repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<PanelParqueo> PanelAsync(CancellationToken ct) => repo.PanelAsync(IdUsuario, ct);

    public Task<List<EspacioParqueoDto>> ListarEspaciosAsync(FiltroEspaciosParqueo f, CancellationToken ct) =>
        repo.ListarEspaciosAsync(IdUsuario, f.SoloDisponibles, f.IncluirInactivos, ct);

    public async Task<EspacioParqueoDto> GuardarEspacioAsync(int? idEspacio, DatosEspacioParqueo d, CancellationToken ct)
    {
        var id = await repo.GuardarEspacioAsync(idEspacio, d, IdUsuario, ct);
        return await ObtenerEspacioAsync(id, ct);
    }

    //Registrar vehículo: el espacio queda ocupado al instante (la hora de entrada la pone la BD)
    public async Task<EspacioParqueoDto> RegistrarEntradaAsync(SolicitudEntradaParqueo s, CancellationToken ct)
    {
        await repo.RegistrarEntradaAsync(s, IdUsuario, ct);
        return await ObtenerEspacioAsync(s.IdEspacio, ct);
    }

    public Task RegistrarSalidaAsync(int idEstancia, SolicitudSalidaParqueo s, CancellationToken ct) =>
        repo.RegistrarSalidaAsync(idEstancia, s.Observaciones, IdUsuario, ct);

    public async Task<EspacioParqueoDto> ReasignarEspacioAsync(int idEstancia, SolicitudReasignarEspacio s, CancellationToken ct)
    {
        await repo.ReasignarEspacioAsync(idEstancia, s.IdEspacio, IdUsuario, ct);
        return await ObtenerEspacioAsync(s.IdEspacio, ct);
    }

    public Task<int> ReportarIncidenteAsync(SolicitudIncidenteParqueo s, CancellationToken ct) =>
        repo.ReportarIncidenteAsync(s, IdUsuario, ct);

    public async Task<ResultadoPaginado<EstanciaParqueoDto>> HistorialAsync(FiltroHistorialParqueo f, CancellationToken ct) =>
        ResultadoPaginado<EstanciaParqueoDto>.Desde(await repo.HistorialAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public async Task<ResultadoPaginado<IncidenteParqueoDto>> IncidentesAsync(FiltroIncidentesParqueo f, CancellationToken ct) =>
        ResultadoPaginado<IncidenteParqueoDto>.Desde(await repo.IncidentesAsync(f, IdUsuario, ct), f.Pagina, f.Tamano, x => x.TotalFilas);

    public Task<List<ReservaParqueoDto>> BuscarReservasAsync(string? texto, CancellationToken ct) =>
        repo.BuscarReservasAsync(texto, IdUsuario, ct);

    private async Task<EspacioParqueoDto> ObtenerEspacioAsync(int idEspacio, CancellationToken ct) =>
        (await repo.ListarEspaciosAsync(IdUsuario, false, true, ct)).FirstOrDefault(e => e.IdEspacio == idEspacio)
        ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "El espacio de parqueo no existe.");
}
