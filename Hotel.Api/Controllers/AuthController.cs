using System.Security.Cryptography;
using System.Text;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;
using Hotel.Api.Seguridad;

namespace Hotel.Api.Controllers;

//Respuesta de login/refrescar. RefreshToken solo viene en el cuerpo para la APP; la WEB lo recibe en una cookie HttpOnly
public sealed record RespuestaSesion(
    string AccessToken, DateTime ExpiraEn, string? RefreshToken, DateTime RefreshExpiraEn, UsuarioSesion Usuario);

[ApiController]
[Route("api/auth")]
public sealed class AuthController(
    ServicioAutenticacion autenticacion,
    IUsuarioActual usuarioActual,
    IOptions<OpcionesSesionWeb> opcionesSesion,
    IConfiguration configuracion) : ControllerBase
{
    private const string CookieRefresh = OpcionesSesionWeb.NombreCookie;

    private string? Ip => HttpContext.Connection.RemoteIpAddress?.ToString();
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    [AllowAnonymous]
    [HttpPost("login")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public async Task<ActionResult<RespuestaSesion>> Login(SolicitudLogin solicitud, CancellationToken ct)
    {
        var sesion = await autenticacion.IniciarSesionAsync(solicitud, Ip, ct);
        return Responder(sesion, refreshEnCuerpo: solicitud.Origen == Origenes.App);
    }

    //La web no manda cuerpo (usa la cookie); la app manda { "refreshToken": "..." }
    [AllowAnonymous]
    [HttpPost("refrescar")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public async Task<ActionResult<RespuestaSesion>> Refrescar(
        [FromBody(EmptyBodyBehavior = EmptyBodyBehavior.Allow)] SolicitudRefresco? solicitud, CancellationToken ct)
    {
        var enCuerpo = !string.IsNullOrWhiteSpace(solicitud?.RefreshToken);
        var token = enCuerpo ? solicitud!.RefreshToken : Request.Cookies[CookieRefresh];
        if (string.IsNullOrWhiteSpace(token))
            throw new ExcepcionNegocio(TipoError.NoAutorizado, "No hay una sesión que renovar.");

        var sesion = await autenticacion.RefrescarAsync(token, Ip, ct);
        return Responder(sesion, refreshEnCuerpo: enCuerpo);
    }

    //Revoca todos los refresh tokens del usuario (todas sus sesiones)
    [HttpPost("cerrar-sesion")]
    public async Task<IActionResult> CerrarSesion(CancellationToken ct)
    {
        await autenticacion.CerrarSesionAsync(IdUsuario, ct);
        BorrarCookie();
        return NoContent();
    }

    [HttpGet("yo")]
    public Task<UsuarioSesion> Yo(CancellationToken ct) => autenticacion.ObtenerUsuarioAsync(IdUsuario, ct);

    //Después del cambio todas las sesiones quedan revocadas: el front debe pedir login de nuevo
    [HttpPost("cambiar-password")]
    public async Task<IActionResult> CambiarPassword(SolicitudCambioPassword solicitud, CancellationToken ct)
    {
        await autenticacion.CambiarPasswordAsync(IdUsuario, solicitud, ct);
        BorrarCookie();
        return NoContent();
    }

    //"Olvidé mi contraseña": siempre 202 para no revelar qué cuentas existen. El correo lleva
    //Recuperacion:UrlRestablecer?token=...; la pantalla del front toma el token y llama a /restablecer-password
    [AllowAnonymous]
    [HttpPost("recuperar-password")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public async Task<IActionResult> RecuperarPassword(SolicitudRecuperacion solicitud, CancellationToken ct)
    {
        //Sin UrlRestablecerApp configurada se usa la pantalla web (también restablece la contraseña de un cliente)
        var url = solicitud.Origen == Origenes.App ? configuracion["Recuperacion:UrlRestablecerApp"] : null;
        if (string.IsNullOrWhiteSpace(url)) url = configuracion["Recuperacion:UrlRestablecer"];
        if (string.IsNullOrWhiteSpace(url)) url = "http://localhost:4200/restablecer-password";
        await autenticacion.SolicitarRecuperacionAsync(solicitud, url, Ip, ct);
        return Accepted();
    }

    [AllowAnonymous]
    [HttpPost("restablecer-password")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public async Task<IActionResult> RestablecerPassword(SolicitudRestablecerPassword solicitud, CancellationToken ct)
    {
        await autenticacion.RestablecerPasswordAsync(solicitud, ct);
        BorrarCookie();
        return NoContent();
    }

    //Autorregistro de clientes desde la app; después se hace login con origen APP
    [AllowAnonymous]
    [HttpPost("registro")]
    [EnableRateLimiting(LimiteAutenticacion.Politica)]
    public async Task<IActionResult> Registro(SolicitudRegistroCliente solicitud, CancellationToken ct)
    {
        var idCliente = await autenticacion.RegistrarClienteAsync(solicitud, ct);
        return StatusCode(StatusCodes.Status201Created, new { idCliente });
    }

    // Se conserva la ruta para responder explícitamente 404; el aprovisionamiento ahora es local.
    [AllowAnonymous]
    [HttpPost("inicializar")]
    public IActionResult Inicializar() => NotFound();

    private RespuestaSesion Responder(ResultadoSesion sesion, bool refreshEnCuerpo)
    {
        if (!refreshEnCuerpo)
            Response.Cookies.Append(CookieRefresh, sesion.RefreshToken, OpcionesCookie(
                new DateTimeOffset(DateTime.SpecifyKind(sesion.RefreshExpira, DateTimeKind.Local))));

        //Las dos expiraciones en UTC (la BD guarda la del refresh en hora local)
        return new RespuestaSesion(sesion.AccessToken, sesion.AccessExpira,
            refreshEnCuerpo ? sesion.RefreshToken : null,
            DateTime.SpecifyKind(sesion.RefreshExpira, DateTimeKind.Local).ToUniversalTime(), sesion.Usuario);
    }

    private void BorrarCookie() => Response.Cookies.Delete(CookieRefresh, OpcionesCookie(null));

    //HttpOnly: el JavaScript del front no puede leerla. Path /api/auth: solo viaja a estos endpoints
    private CookieOptions OpcionesCookie(DateTimeOffset? expira)
        => opcionesSesion.Value.CrearCookie(expira);
}
