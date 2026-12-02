using Hotel.Api.Habitaciones;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

[ApiController]
[Authorize]
[Route("api/perfil")]
public sealed class PerfilController(ServicioPerfil servicio, AlmacenFotos fotos) : ControllerBase
{
    [HttpGet]
    public Task<RespuestaPerfil> Obtener(CancellationToken ct) => servicio.ObtenerAsync(ct);

    [HttpPut]
    public Task<RespuestaPerfil> Editar(EditarPerfil datos, CancellationToken ct) => servicio.EditarAsync(datos, ct);

    [HttpPut("usuario")]
    public Task<RespuestaPerfil> Nombre(CambiarNombreUsuario datos, CancellationToken ct) => servicio.CambiarNombreAsync(datos, ct);

    [HttpPost("foto")]
    [RequestSizeLimit(6 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 6 * 1024 * 1024)]
    public async Task<RespuestaPerfil> Subir([FromForm] IFormFile archivo, CancellationToken ct)
    {
        await servicio.ObtenerAsync(ct);
        var referencia = await fotos.GuardarAsync(archivo, ct, perfil: true);
        return await servicio.GuardarFotoAsync(referencia, ct);
    }

    [HttpGet("foto")]
    public async Task<IActionResult> Foto(CancellationToken ct)
    {
        var referencia = await servicio.ArchivoAsync(ct);
        var ruta = fotos.Ruta(referencia, perfil: true);
        if (!System.IO.File.Exists(ruta)) return NotFound();
        Response.Headers.CacheControl = "private, no-store";
        Response.Headers.XContentTypeOptions = "nosniff";
        var tipo = Path.GetExtension(referencia) switch
        {
            ".jpg" => "image/jpeg", ".png" => "image/png", _ => "image/webp"
        };
        return PhysicalFile(ruta, tipo);
    }
}
