using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Reservas;

//Clientes (recepción)

//Datos de contacto editables (rol_api solo puede actualizar estas columnas de dbo.Persona)
public sealed record DatosContacto(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(60)] string Nombre,
    [Required(ErrorMessage = "Indique los apellidos."), StringLength(100)] string Apellidos,
    [Required(ErrorMessage = "Indique el correo."), EmailAddress(ErrorMessage = "El correo no es válido."), StringLength(150)] string Correo,
    [StringLength(20)] string? Telefono = null);

public sealed record ClienteDto(
    int IdCliente, string TipoIdentificacion, string Identificacion, string Nombre, string Apellidos, string Correo,
    string? Telefono, bool EsFrecuente, int EstadiasCompletadas, bool Activo, DateTime FechaRegistro, int ReservasVigentes);

//Descuentos

public sealed record DatosDescuento(
    [Required(ErrorMessage = "Indique el nombre."), StringLength(80)] string Nombre,
    [Required, RegularExpression("^(PROMOCION|CLIENTE_FRECUENTE|CORTESIA)$",
        ErrorMessage = "La clase debe ser PROMOCION, CLIENTE_FRECUENTE o CORTESIA.")] string Clase,
    [Required, RegularExpression("^(PORCENTAJE|MONTO)$", ErrorMessage = "El tipo debe ser PORCENTAJE o MONTO.")] string Tipo,
    decimal Valor,
    [Required, RegularExpression("^(HOSPEDAJE|SERVICIO_HABITACION|TODO)$",
        ErrorMessage = "Aplica a debe ser HOSPEDAJE, SERVICIO_HABITACION o TODO.")] string AplicaA,
    [StringLength(30)] string? Codigo = null,
    DateOnly? FechaInicio = null,
    DateOnly? FechaFin = null,
    int? IdTemporada = null,
    [Range(1, 60)] byte? MinNoches = null,
    int? UsosMaximos = null);

public sealed record DescuentoDto(
    int IdDescuento, string? Codigo, string Nombre, string Clase, string Tipo, decimal Valor, string AplicaA,
    DateOnly? FechaInicio, DateOnly? FechaFin, int? IdTemporada, string? Temporada, byte? MinNoches, int? UsosMaximos,
    int UsosVigentes, bool Activo);

public sealed record PoliticaCancelacionDto(string Nombre, int HorasMinimas, decimal PorcentajePenalizacion);
