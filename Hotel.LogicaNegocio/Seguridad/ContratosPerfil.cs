using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Seguridad;

public sealed record RolSesion(string Codigo, string Nombre, int NivelAutoridad);
public sealed record PerfilUsuario(
    int IdUsuario, string NombreUsuario, string Nombre, string Apellidos, string Correo,
    string? Telefono, bool Activo, bool DebeCambiarPassword, string? RutaArchivo);
public sealed record RespuestaPerfil(
    int IdUsuario, string NombreUsuario, string Nombre, string Apellidos, string Correo,
    string? Telefono, bool Activo, bool DebeCambiarPassword, IReadOnlyList<RolSesion> Roles, string? FotoUrl);
public sealed record EditarPerfil(
    [Required, StringLength(60), NombrePersonal] string Nombre,
    [Required, StringLength(100), NombrePersonal] string Apellidos,
    [Required, CorreoContacto, StringLength(150)] string Correo,
    [StringLength(30), TelefonoContacto] string? Telefono);
public sealed record CambiarNombreUsuario(
    [Required, RegularExpression(FormatoSeguridad.NombreUsuario)] string NombreUsuario);
public sealed record DatosPersonaInicial(
    [RegularExpression("^(CEDULA|DIMEX|PASAPORTE)$")] string? TipoIdentificacion,
    [Required, StringLength(30)] string Identificacion,
    [Required, StringLength(60), NombrePersonal] string Nombre,
    [Required, StringLength(100), NombrePersonal] string Apellidos,
    [Required, CorreoContacto, StringLength(150)] string Correo,
    [StringLength(30), TelefonoContacto] string? Telefono = null);
public sealed record SolicitudAprovisionarJefe(
    [Required, RegularExpression(FormatoSeguridad.NombreUsuario)] string NombreUsuario,
    [Required, StringLength(128, MinimumLength = 7)] string Password,
    [Required] DatosPersonaInicial Persona,
    [Required] DatosEmpleado Empleado);
public sealed record ResultadoAprovisionamiento(int IdUsuario, bool Creado);

public interface IRepositorioPerfil
{
    Task<PerfilUsuario?> ObtenerAsync(int id, CancellationToken ct);
    Task<IReadOnlyList<RolSesion>> RolesAsync(int id, CancellationToken ct);
    Task EditarAsync(int id, EditarPerfil datos, CancellationToken ct);
    Task CambiarNombreAsync(int id, string nombre, CancellationToken ct);
    Task GuardarFotoAsync(int id, string referencia, CancellationToken ct);
    Task<bool> EstaInicializadoAsync(CancellationToken ct);
    Task<bool> RequiereTipoIdentificacionAsync(CancellationToken ct);
    Task<ResultadoAprovisionamiento> AprovisionarAsync(SolicitudAprovisionarJefe datos, string hash, CancellationToken ct);
}
