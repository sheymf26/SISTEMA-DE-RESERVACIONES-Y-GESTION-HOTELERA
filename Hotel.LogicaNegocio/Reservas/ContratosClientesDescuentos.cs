using Hotel.LogicaNegocio.Validaciones;
using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Reservas;

//Clientes (recepción)

//Datos de contacto editables (rol_api solo puede actualizar estas columnas de dbo.Persona)
public sealed record DatosContacto(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(60), NombrePersonal] string Nombre,
    [Required(ErrorMessage = "Indique los apellidos."), StringLength(100), NombrePersonal] string Apellidos,
    [Required(ErrorMessage = "Indique el correo."), CorreoContacto, StringLength(150)] string Correo,
    [StringLength(30), TelefonoContacto] string? Telefono = null);

public sealed record ClienteDto(
    int IdCliente, string TipoIdentificacion, string Identificacion, string Nombre, string Apellidos, string Correo,
    string? Telefono, bool EsFrecuente, int EstadiasCompletadas, bool Activo, DateTime FechaRegistro, int ReservasVigentes);

//Descuentos

public sealed record DatosDescuento(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(80)] string Nombre,
    [Required, RegularExpression("^(PROMOCION|CLIENTE_FRECUENTE|CORTESIA)$",
        ErrorMessage = "La clase debe ser PROMOCION, CLIENTE_FRECUENTE o CORTESIA.")] string Clase,
    [Required, RegularExpression("^(PORCENTAJE|MONTO)$", ErrorMessage = "El tipo debe ser PORCENTAJE o MONTO.")] string Tipo,
    [MontoPositivo] decimal Valor,
    [Required, RegularExpression("^(HOSPEDAJE|SERVICIO_HABITACION|TODO)$",
        ErrorMessage = "Aplica a debe ser HOSPEDAJE, SERVICIO_HABITACION o TODO.")] string AplicaA,
    [StringLength(30)] string? Codigo = null,
    DateOnly? FechaInicio = null,
    DateOnly? FechaFin = null,
    int? IdTemporada = null,
    [Range(1, 60)] byte? MinNoches = null,
    [Range(1, int.MaxValue)] int? UsosMaximos = null) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Tipo == "PORCENTAJE" && Valor > 100) yield return new("El descuento porcentual no puede superar 100 %.", [nameof(Valor)]);
        if (FechaInicio == default(DateOnly) || FechaFin == default(DateOnly) || (FechaInicio.HasValue && FechaFin.HasValue && FechaFin < FechaInicio)) yield return new("Revise las fechas de vigencia del descuento.", [nameof(FechaFin)]);
    }
}

public sealed record DescuentoDto(
    int IdDescuento, string? Codigo, string Nombre, string Clase, string Tipo, decimal Valor, string AplicaA,
    DateOnly? FechaInicio, DateOnly? FechaFin, int? IdTemporada, string? Temporada, byte? MinNoches, int? UsosMaximos,
    int UsosVigentes, bool Activo);

public sealed record PoliticaCancelacionDto(string Nombre, int HorasMinimas, decimal PorcentajePenalizacion);
