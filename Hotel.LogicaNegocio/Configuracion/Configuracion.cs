using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Configuracion;

//Módulo CONFIGURACION (migración 012): datos del hotel, parámetros de las reglas, horarios de servicios y
//correos automáticos. Habitaciones, empleados y usuarios tienen sus propios módulos. Las tarifas de cada tipo
//de habitación se editan en Habitaciones; promociones y temporadas en sus endpoints actuales.
//Un parámetro sensible cambiado por alguien que no es el Jefe General queda pendiente de aprobación

//Entrada

public sealed record DatosHotel(
    [Required(ErrorMessage = "Indique el nombre del hotel."), StringLength(100)] string NombreHotel,
    [StringLength(30), TelefonoContacto] string? Telefono = null,
    [CorreoContacto, StringLength(150)] string? Correo = null,
    [StringLength(300)] string? Direccion = null);

public sealed record SolicitudParametro(
    //Hasta 12 dígitos: la cédula jurídica del emisor (FE_IDENTIFICACION_EMISOR) tiene 10; el rango fino lo valida la BD
    [Range(typeof(decimal), "0", "999999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "El valor debe estar entre 0 y 999 999 999 999.")] decimal Valor,
    [StringLength(500)] string? Motivo = null);

public sealed record DatosHorario(
    TimeOnly HoraApertura,
    TimeOnly HoraCierre,
    bool Activo = true);           // false = sin restricción de horario

public sealed record SolicitudPreferencia(bool Activa);

//Salida

public sealed class InformacionHotelDto
{
    public string NombreHotel { get; init; } = "";
    public string? Telefono { get; init; }
    public string? Correo { get; init; }
    public string? Direccion { get; init; }
    public string? LogoArchivo { get; init; }
    public DateTime FechaModificacion { get; init; }
    public string? ModificadoPor { get; init; }
    public bool TieneLogo => LogoArchivo is not null;
}

public sealed class ParametroDto
{
    public string Clave { get; init; } = "";
    public decimal Valor { get; init; }
    public string Descripcion { get; init; } = "";
    public string? Categoria { get; init; }
    public bool Sensible { get; init; }
    public decimal? ValorMinimo { get; init; }
    public decimal? ValorMaximo { get; init; }
    public string? SolicitudPendiente { get; init; }
}

//Aplicado = true: ya rige. false: quedó la solicitud IdSolicitud para el Jefe General
public sealed record ResultadoParametro(bool Aplicado, int? IdSolicitud, ParametroDto Parametro);

public sealed class HorarioServicioDto
{
    public string Servicio { get; init; } = "";
    public TimeSpan? HoraApertura { get; init; }
    public TimeSpan? HoraCierre { get; init; }
    public bool Activo { get; init; }
    public DateTime? FechaModificacion { get; init; }
    public bool AbiertoAhora { get; init; }
}

public sealed class PreferenciaNotificacionDto
{
    public string Tipo { get; init; } = "";
    public string Descripcion { get; init; } = "";
    public bool Activa { get; init; }
    public DateTime? FechaModificacion { get; init; }
}

public interface IRepositorioConfiguracion
{
    Task<InformacionHotelDto?> ObtenerHotelAsync(CancellationToken ct);
    Task GuardarHotelAsync(DatosHotel d, int idUsuario, CancellationToken ct);
    Task<string?> GuardarLogoAsync(string archivo, int idUsuario, CancellationToken ct);   // devuelve el logo anterior
    Task<List<ParametroDto>> ListarParametrosAsync(string? categoria, int idUsuario, CancellationToken ct);
    Task<int?> ActualizarParametroAsync(string clave, decimal valor, string? motivo, int idUsuario, CancellationToken ct);
    Task<List<HorarioServicioDto>> ListarHorariosAsync(int idUsuario, CancellationToken ct);
    Task GuardarHorarioAsync(string servicio, DatosHorario d, int idUsuario, CancellationToken ct);
    Task<List<PreferenciaNotificacionDto>> ListarPreferenciasAsync(int idUsuario, CancellationToken ct);
    Task GuardarPreferenciaAsync(string tipo, bool activa, int idUsuario, CancellationToken ct);
}

public sealed class ServicioConfiguracion(IRepositorioConfiguracion repo, IUsuarioActual usuarioActual)
{
    private static readonly string[] Servicios = ["RECEPCION", "RESTAURANTE", "COCTELERIA", "SERVICIO_HABITACION", "PISCINA", "PARQUEO"];

    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    //Información pública para cualquier sesión (encabezados, PDF de cotizaciones). Sin registrar: 404
    public async Task<InformacionHotelDto> ObtenerHotelAsync(CancellationToken ct)
    {
        _ = IdUsuario;
        return await repo.ObtenerHotelAsync(ct)
               ?? throw new ExcepcionNegocio(TipoError.NoEncontrado, "La información del hotel todavía no se ha registrado.");
    }

    public async Task<InformacionHotelDto> GuardarHotelAsync(DatosHotel d, CancellationToken ct)
    {
        await repo.GuardarHotelAsync(d with { NombreHotel = DatosEntrada.Texto(d.NombreHotel), Telefono = DatosEntrada.Telefono(d.Telefono), Correo = string.IsNullOrWhiteSpace(d.Correo) ? null : d.Correo.Trim().ToLowerInvariant(), Direccion = d.Direccion?.Trim() }, IdUsuario, ct);
        return await ObtenerHotelAsync(ct);
    }

    public Task<string?> GuardarLogoAsync(string archivo, CancellationToken ct) => repo.GuardarLogoAsync(archivo, IdUsuario, ct);

    public Task<List<ParametroDto>> ListarParametrosAsync(string? categoria, CancellationToken ct) =>
        repo.ListarParametrosAsync(categoria, IdUsuario, ct);

    public async Task<ResultadoParametro> ActualizarParametroAsync(string clave, SolicitudParametro s, CancellationToken ct)
    {
        var idSolicitud = await repo.ActualizarParametroAsync(clave.Trim().ToUpperInvariant(), s.Valor, s.Motivo, IdUsuario, ct);
        var parametro = (await repo.ListarParametrosAsync(null, IdUsuario, ct)).First(p => p.Clave == clave.Trim().ToUpperInvariant());
        return new ResultadoParametro(idSolicitud is null, idSolicitud, parametro);
    }

    public Task<List<HorarioServicioDto>> ListarHorariosAsync(CancellationToken ct) => repo.ListarHorariosAsync(IdUsuario, ct);

    public async Task<List<HorarioServicioDto>> GuardarHorarioAsync(string servicio, DatosHorario d, CancellationToken ct)
    {
        servicio = servicio.Trim().ToUpperInvariant();
        if (!Servicios.Contains(servicio))
            throw new ExcepcionNegocio(TipoError.Validacion, "Servicio inválido: " + string.Join(", ", Servicios) + ".");
        await repo.GuardarHorarioAsync(servicio, d, IdUsuario, ct);
        return await repo.ListarHorariosAsync(IdUsuario, ct);
    }

    public Task<List<PreferenciaNotificacionDto>> ListarPreferenciasAsync(CancellationToken ct) => repo.ListarPreferenciasAsync(IdUsuario, ct);

    public async Task<List<PreferenciaNotificacionDto>> GuardarPreferenciaAsync(string tipo, SolicitudPreferencia s, CancellationToken ct)
    {
        await repo.GuardarPreferenciaAsync(tipo.Trim().ToUpperInvariant(), s.Activa, IdUsuario, ct);
        return await repo.ListarPreferenciasAsync(IdUsuario, ct);
    }
}
