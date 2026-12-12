using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Abstracciones;
using Hotel.LogicaNegocio.Errores;

namespace Hotel.LogicaNegocio.Reportes;

//Módulo REPORTES: las consultas viven en los procedimientos rep.* (migración 010), que también exigen REPORTES:V

public sealed class FiltroReporte
{
    [Required(ErrorMessage = "Indique la fecha inicial.")] public DateOnly? Desde { get; init; }
    [Required(ErrorMessage = "Indique la fecha final."), FechaPosterior(nameof(Desde), PermiteIgual = true)] public DateOnly? Hasta { get; init; }
    [RegularExpression("^(DIA|MES)$", ErrorMessage = "La agrupación debe ser DIA o MES.")] public string Agrupacion { get; init; } = "DIA";
    [Range(1, 100)] public int Top { get; init; } = 20;
}

public sealed class FilaIngresos
{
    public DateTime Periodo { get; init; }
    public int Comprobantes { get; init; }
    public int NotasCredito { get; init; }
    public decimal Hospedaje { get; init; }
    public decimal ServicioHabitacion { get; init; }
    public decimal Penalizaciones { get; init; }
    public decimal Descuentos { get; init; }
    public decimal Impuestos { get; init; }
    public decimal Total { get; init; }
}

public sealed class FilaOcupacion
{
    public DateTime Fecha { get; init; }
    public int Habitaciones { get; init; }
    public int Ocupadas { get; init; }
    public decimal PorcentajeOcupacion { get; init; }
    public decimal IngresoHospedaje { get; init; }
    public decimal TarifaPromedio { get; init; }        // ADR
    public decimal IngresoPorHabitacion { get; init; }  // RevPAR
}

public sealed class FilaClienteFrecuente
{
    public int IdCliente { get; init; }
    public string Cliente { get; init; } = "";
    public string Correo { get; init; } = "";
    public bool EsFrecuente { get; init; }
    public int EstadiasCompletadas { get; init; }
    public int Estadias { get; init; }
    public int Noches { get; init; }
    public decimal TotalReservado { get; init; }
    public DateTime UltimaSalida { get; init; }
}

public sealed class FilaProductoVendido
{
    public int IdProducto { get; init; }
    public string Producto { get; init; } = "";
    public string Categoria { get; init; } = "";
    public int Cantidad { get; init; }
    public decimal Ingreso { get; init; }
    public int Pedidos { get; init; }
}

public sealed class ResumenDia
{
    public DateTime Fecha { get; init; }
    public int Habitaciones { get; init; }
    public int Ocupadas { get; init; }
    public int EnLimpieza { get; init; }
    public int LlegadasPendientes { get; init; }
    public int SalidasPendientes { get; init; }
    public int ReservasSinAnticipo { get; init; }
    public int PedidosEnCurso { get; init; }
    public decimal FacturadoMes { get; init; }
    public int ComprobantesSinRespuesta { get; init; }
    public int ComprobantesRechazados { get; init; }
}

public interface IRepositorioReportes
{
    Task<List<FilaIngresos>> IngresosAsync(int idUsuario, DateOnly desde, DateOnly hasta, string agrupacion, CancellationToken ct);
    Task<List<FilaOcupacion>> OcupacionAsync(int idUsuario, DateOnly desde, DateOnly hasta, CancellationToken ct);
    Task<List<FilaClienteFrecuente>> ClientesFrecuentesAsync(int idUsuario, DateOnly desde, DateOnly hasta, int top, CancellationToken ct);
    Task<List<FilaProductoVendido>> ProductosMasVendidosAsync(int idUsuario, DateOnly desde, DateOnly hasta, int top, CancellationToken ct);
    Task<ResumenDia> ResumenDiaAsync(int idUsuario, CancellationToken ct);
}

public sealed class ServicioReportes(IRepositorioReportes repo, IUsuarioActual usuarioActual)
{
    private int IdUsuario => usuarioActual.IdUsuario
                             ?? throw new ExcepcionNegocio(TipoError.NoAutorizado, "Debe iniciar sesión.");

    public Task<List<FilaIngresos>> IngresosAsync(FiltroReporte f, CancellationToken ct) =>
        repo.IngresosAsync(IdUsuario, f.Desde!.Value, f.Hasta!.Value, f.Agrupacion, ct);

    public Task<List<FilaOcupacion>> OcupacionAsync(FiltroReporte f, CancellationToken ct) =>
        repo.OcupacionAsync(IdUsuario, f.Desde!.Value, f.Hasta!.Value, ct);

    public Task<List<FilaClienteFrecuente>> ClientesFrecuentesAsync(FiltroReporte f, CancellationToken ct) =>
        repo.ClientesFrecuentesAsync(IdUsuario, f.Desde!.Value, f.Hasta!.Value, f.Top, ct);

    public Task<List<FilaProductoVendido>> ProductosMasVendidosAsync(FiltroReporte f, CancellationToken ct) =>
        repo.ProductosMasVendidosAsync(IdUsuario, f.Desde!.Value, f.Hasta!.Value, f.Top, ct);

    public Task<ResumenDia> ResumenDiaAsync(CancellationToken ct) => repo.ResumenDiaAsync(IdUsuario, ct);
}
