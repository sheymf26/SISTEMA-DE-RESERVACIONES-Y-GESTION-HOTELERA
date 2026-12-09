using Hotel.Api.Habitaciones;
using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Configuracion;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo CONFIGURACION. Políticas de cancelación, temporadas, promociones, menú y tarifas de habitación siguen en sus
//endpoints actuales (/api/politicas-cancelacion, /api/temporadas, /api/descuentos, /api/productos-menu, /api/tipos-habitacion)
[ApiController]
[Route("api/configuracion")]
public sealed class ConfiguracionController(ServicioConfiguracion configuracion, AlmacenFotos almacen) : ControllerBase
{
    //Pestaña 1: información del hotel (la lee cualquier sesión: encabezados y PDF de cotizaciones)
    [HttpGet("hotel")]
    public Task<InformacionHotelDto> Hotel(CancellationToken ct) => configuracion.ObtenerHotelAsync(ct);

    [HttpPut("hotel")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Editar)]
    public Task<InformacionHotelDto> GuardarHotel(DatosHotel datos, CancellationToken ct) => configuracion.GuardarHotelAsync(datos, ct);

    //Logotipo JPG, PNG o WebP de hasta 5 MB (mismas validaciones que las fotografías)
    [HttpPost("hotel/logo")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Editar)]
    [RequestSizeLimit(6 * 1024 * 1024)]
    [RequestFormLimits(MultipartBodyLengthLimit = 6 * 1024 * 1024)]
    public async Task<InformacionHotelDto> GuardarLogo([FromForm] IFormFile archivo, CancellationToken ct)
    {
        var nombre = await almacen.GuardarLogoAsync(archivo, ct);
        await configuracion.GuardarLogoAsync(nombre, ct);       // el archivo anterior se conserva (igual que las fotos)
        return await configuracion.ObtenerHotelAsync(ct);
    }

    [HttpGet("hotel/logo")]
    public async Task<IActionResult> Logo(CancellationToken ct)
    {
        var hotel = await configuracion.ObtenerHotelAsync(ct);
        if (hotel.LogoArchivo is null) return NotFound();
        var ruta = almacen.RutaLogo(hotel.LogoArchivo);
        if (!System.IO.File.Exists(ruta)) return NotFound();
        Response.Headers.XContentTypeOptions = "nosniff";
        var tipo = Path.GetExtension(ruta) switch { ".png" => "image/png", ".webp" => "image/webp", _ => "image/jpeg" };
        return PhysicalFile(ruta, tipo);
    }

    //Pestañas 2 a 4: parámetros (?categoria=RESERVAS|ABONOS|IMPUESTOS|SEGURIDAD|COCINA|PLANILLA|CORREO|APROBACIONES|COTIZACIONES)
    [HttpGet("parametros")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Ver)]
    public Task<List<ParametroDto>> Parametros([FromQuery] string? categoria, CancellationToken ct) =>
        configuracion.ListarParametrosAsync(categoria, ct);

    //200 si ya rige; 202 si es sensible y quedó la solicitud para el Jefe General
    [HttpPut("parametros/{clave}")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Editar)]
    public async Task<IActionResult> ActualizarParametro(string clave, SolicitudParametro solicitud, CancellationToken ct)
    {
        var resultado = await configuracion.ActualizarParametroAsync(clave, solicitud, ct);
        return resultado.Aplicado ? Ok(resultado) : StatusCode(StatusCodes.Status202Accepted, resultado);
    }

    [HttpGet("horarios")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Ver)]
    public Task<List<HorarioServicioDto>> Horarios(CancellationToken ct) => configuracion.ListarHorariosAsync(ct);

    //servicio: RECEPCION, RESTAURANTE, COCTELERIA, SERVICIO_HABITACION, PISCINA o PARQUEO. activo = false quita la restricción
    [HttpPut("horarios/{servicio}")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Editar)]
    public Task<List<HorarioServicioDto>> GuardarHorario(string servicio, DatosHorario datos, CancellationToken ct) =>
        configuracion.GuardarHorarioAsync(servicio, datos, ct);

    [HttpGet("notificaciones")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Ver)]
    public Task<List<PreferenciaNotificacionDto>> Notificaciones(CancellationToken ct) => configuracion.ListarPreferenciasAsync(ct);

    [HttpPut("notificaciones/{tipo}")]
    [Permiso(Modulos.Configuracion, AccionPermiso.Editar)]
    public Task<List<PreferenciaNotificacionDto>> GuardarNotificacion(string tipo, SolicitudPreferencia solicitud, CancellationToken ct) =>
        configuracion.GuardarPreferenciaAsync(tipo, solicitud, ct);
}
