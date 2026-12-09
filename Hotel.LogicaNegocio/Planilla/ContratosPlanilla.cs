using System.ComponentModel.DataAnnotations;
using Hotel.LogicaNegocio.Seguridad;

namespace Hotel.LogicaNegocio.Planilla;

//Formato de entrada; cálculos (CCSS, horas extra, neto) y reglas (periodo, separación de funciones) los hace la BD

//Entrada

public sealed record DatosPuesto(
    [Required(ErrorMessage = "Indique el nombre del puesto."), StringLength(60)] string Nombre,
    int? IdRol = null,          // rol sugerido al crearle usuario en la web
    bool Activo = true);

public sealed class FiltroEmpleados
{
    public string? Texto { get; init; }            // nombre, apellidos, identificación o correo
    public int? IdPuesto { get; init; }
    public bool? Activo { get; init; }
    [Range(1, int.MaxValue)] public int Pagina { get; init; } = 1;
    [Range(1, 100)] public int Tamano { get; init; } = 20;
}

//Si la persona ya existía (p. ej. era cliente) se reutiliza: mismo IdPersona
public sealed record SolicitudEmpleado([Required] DatosPersona Persona, [Required] DatosEmpleado Empleado);

public sealed record DatosLaborales(
    [Range(1, int.MaxValue, ErrorMessage = "Indique el puesto.")] int IdPuesto,
    [Required, RegularExpression("^(MENSUAL|POR_HORA)$", ErrorMessage = "El tipo de salario debe ser MENSUAL o POR_HORA.")] string TipoSalario,
    [Range(typeof(decimal), "0.01", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "El salario debe ser mayor a cero.")] decimal MontoSalario,
    [StringLength(34)] string? CuentaIBAN = null,    // se aceptan espacios; se guardan los 22 caracteres sin ellos
    [StringLength(500)] string? MotivoCambio = null); // motivo para el Jefe General si cambia el salario

//La baja quita los roles del sistema y cierra sus sesiones (trigger de rh.Empleado)
public sealed record SolicitudBajaEmpleado(DateOnly FechaSalida);

public sealed class FiltroHoras
{
    public int? IdEmpleado { get; init; }
    public DateOnly? Desde { get; init; }
    public DateOnly? Hasta { get; init; }
    public bool? Aprobado { get; init; }
}

//Uno por empleado y día: si ya existe se reemplaza y vuelve a quedar sin aprobar
public sealed record SolicitudHoras(
    [Range(1, int.MaxValue, ErrorMessage = "Indique el empleado.")] int IdEmpleado,
    DateOnly Fecha,
    [Range(typeof(decimal), "0", "12", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "Las horas ordinarias deben estar entre 0 y 12.")] decimal HorasOrdinarias,
    [Range(typeof(decimal), "0", "4", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true,
           ErrorMessage = "Las horas extra deben estar entre 0 y 4.")] decimal HorasExtra = 0);

public sealed record SolicitudAprobarHoras([Required, MinLength(1, ErrorMessage = "Indique los registros."), MaxLength(500)] List<int> IdsRegistro);

public sealed record SolicitudPlanilla(
    [Required, RegularExpression("^(QUINCENAL|MENSUAL)$", ErrorMessage = "El periodo debe ser QUINCENAL o MENSUAL.")] string TipoPeriodo,
    DateOnly FechaInicio,
    DateOnly FechaFin,
    DateOnly FechaPago);

public sealed class FiltroPlanillas
{
    public string? Estado { get; init; }
    public int? Anio { get; init; }
}

//Solo en BORRADOR (el trigger lo impide después de aprobada)
public sealed record AjusteLineaPlanilla(
    [Range(typeof(decimal), "0", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true)] decimal Bonificaciones,
    [Range(typeof(decimal), "0", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true)] decimal ImpuestoRenta,
    [Range(typeof(decimal), "0", "9999999999", ParseLimitsInInvariantCulture = true, ConvertValueInInvariantCulture = true)] decimal OtrasDeducciones);

//Salida

public sealed record PuestoDto(int IdPuesto, string Nombre, int? IdRol, bool Activo, int Empleados);

public sealed record EmpleadoResumen(
    int IdEmpleado, string NombreCompleto, string Identificacion, string Correo, string? Telefono, int IdPuesto, string Puesto,
    string TipoSalario, decimal MontoSalario, DateOnly FechaIngreso, DateOnly? FechaSalida, bool Activo);

public sealed record PaginaEmpleados(int Total, int Pagina, int Tamano, List<EmpleadoResumen> Items);

public sealed record EmpleadoDto(
    int IdEmpleado, string TipoIdentificacion, string Identificacion, string Nombre, string Apellidos, string Correo, string? Telefono,
    int IdPuesto, string Puesto, string TipoSalario, decimal MontoSalario, string? CuentaIBAN,
    DateOnly FechaIngreso, DateOnly? FechaSalida, bool Activo);

public sealed record RegistroHorasDto(int IdRegistro, int IdEmpleado, string Empleado, DateOnly Fecha,
                                      decimal HorasOrdinarias, decimal HorasExtra, bool Aprobado);

public sealed record PlanillaResumen(
    int IdPlanilla, string TipoPeriodo, DateOnly FechaInicio, DateOnly FechaFin, DateOnly FechaPago, string Estado,
    int Empleados, decimal TotalBruto, decimal TotalDeducciones, decimal TotalNeto,
    string CreadaPor, string? AprobadaPor, DateTime FechaCreacion, DateTime? FechaAprobacion);

public sealed record LineaPlanillaDto(
    int IdPlanillaDetalle, int IdEmpleado, string Empleado, string Puesto, decimal SalarioBase, decimal HorasOrdinarias,
    decimal HorasExtra, decimal MontoHorasExtra, decimal Bonificaciones, decimal SalarioBruto, decimal PorcentajeCCSS,
    decimal DeduccionCCSS, decimal ImpuestoRenta, decimal OtrasDeducciones, decimal SalarioNeto);

public sealed record PlanillaDto(PlanillaResumen Resumen, List<LineaPlanillaDto> Lineas);
