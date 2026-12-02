using Hotel.Api.Estado;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Diagnostics.HealthChecks;

namespace Hotel.Api.Controllers;

// Alias conservado para la comprobación de dependencias, sin detalles internos.
[ApiController]
[AllowAnonymous]
[Route("api/salud")]
public sealed class SaludController(HealthCheckService estado) : ControllerBase
{
    [HttpGet]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Get(CancellationToken ct)
    {
        var report = await estado.CheckHealthAsync(r => r.Tags.Contains("ready"), ct);
        return new JsonResult(RespuestaEstado.Crear(report))
        {
            StatusCode = report.Status == HealthStatus.Healthy ? 200 : 503
        };
    }
}