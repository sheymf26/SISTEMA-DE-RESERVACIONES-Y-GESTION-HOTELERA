namespace Hotel.Api.Despliegue;

// Configuración de arranque controlada por el administrador del host, nunca por HTTP.
// No se puede reabrir un contenedor cerrado sin sustituirlo explícitamente.
public static class CierreOperativo
{
    public static bool SoloSondas(IConfiguration config) => config.GetValue<bool>("Despliegue:SoloSondas");

    public static void UsarCierreOperativo(this WebApplication app, bool cerrado)
    {
        if (!cerrado) return;
        app.Use(async (http, next) =>
        {
            if (HttpMethods.IsGet(http.Request.Method) &&
                (http.Request.Path == "/health" || http.Request.Path == "/health/ready"))
            {
                await next(http);
                return;
            }
            http.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
            http.Response.Headers.CacheControl = "no-store";
            http.Response.Headers.RetryAfter = "60";
            await http.Response.WriteAsJsonAsync(new { estado = "mantenimiento" }, http.RequestAborted);
        });
    }
}
