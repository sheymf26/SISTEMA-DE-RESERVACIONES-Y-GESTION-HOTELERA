using Hotel.Api.Despliegue;

namespace Hotel.Api.Seguridad;

// SameSite=None requiere comprobar el origen de operaciones que utilizan cookies.
public sealed class ControlOrigenSesion(RequestDelegate next)
{
    public async Task InvokeAsync(HttpContext http, OrigenesAutorizados autorizados)
    {
        var request = http.Request;
        if (request.Path.StartsWithSegments("/api/auth") &&
            !HttpMethods.IsGet(request.Method) && !HttpMethods.IsHead(request.Method) &&
            !HttpMethods.IsOptions(request.Method))
        {
            var origen = request.Headers.Origin.ToString();
            var mismoOrigen = string.Equals(origen, $"{request.Scheme}://{request.Host}", StringComparison.OrdinalIgnoreCase);
            var autorizado = mismoOrigen || autorizados.Valores.Contains(origen, StringComparer.OrdinalIgnoreCase);
            var usaCookie = request.Cookies.ContainsKey(OpcionesSesionWeb.NombreCookie);
            if ((!string.IsNullOrEmpty(origen) && !autorizado) || (usaCookie && string.IsNullOrEmpty(origen)))
            {
                await Results.Problem(statusCode: StatusCodes.Status403Forbidden,
                    title: "Origen no autorizado",
                    detail: "La operación de sesión debe proceder de un origen autorizado.").ExecuteAsync(http);
                return;
            }
        }
        await next(http);
    }
}
