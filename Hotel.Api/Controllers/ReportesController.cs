using Hotel.Api.Seguridad;
using Hotel.LogicaNegocio.Reportes;
using Hotel.LogicaNegocio.Seguridad;
using Microsoft.AspNetCore.Mvc;

namespace Hotel.Api.Controllers;

//Módulo REPORTES (solo lectura). Rango máximo: un año. Los SP rep.* vuelven a exigir REPORTES:V
[ApiController]
[Route("api/reportes")]
[Permiso(Modulos.Reportes, AccionPermiso.Ver)]
public sealed class ReportesController(ServicioReportes reportes) : ControllerBase
{
    //Indicadores del día para el dashboard
    [HttpGet("resumen")]
    public Task<ResumenDia> Resumen(CancellationToken ct) => reportes.ResumenDiaAsync(ct);

    //?desde=2026-12-01&hasta=2026-12-31&agrupacion=DIA|MES (las notas de crédito restan)
    [HttpGet("ingresos")]
    public Task<List<FilaIngresos>> Ingresos([FromQuery] FiltroReporte filtro, CancellationToken ct) => reportes.IngresosAsync(filtro, ct);

    //Ocupación por noche, tarifa promedio (ADR) e ingreso por habitación disponible (RevPAR)
    [HttpGet("ocupacion")]
    public Task<List<FilaOcupacion>> Ocupacion([FromQuery] FiltroReporte filtro, CancellationToken ct) => reportes.OcupacionAsync(filtro, ct);

    //?desde=...&hasta=...&top=20
    [HttpGet("clientes-frecuentes")]
    public Task<List<FilaClienteFrecuente>> ClientesFrecuentes([FromQuery] FiltroReporte filtro, CancellationToken ct) =>
        reportes.ClientesFrecuentesAsync(filtro, ct);

    [HttpGet("productos-mas-vendidos")]
    public Task<List<FilaProductoVendido>> ProductosMasVendidos([FromQuery] FiltroReporte filtro, CancellationToken ct) =>
        reportes.ProductosMasVendidosAsync(filtro, ct);
}
