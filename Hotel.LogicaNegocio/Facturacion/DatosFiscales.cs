using System.ComponentModel.DataAnnotations;
using System.Text.RegularExpressions;

namespace Hotel.LogicaNegocio.Facturacion;

// Valida formato; no consulta padrones tributarios ni acredita la existencia de una identificación.
public sealed record DatosPerfilFiscal(
    [Required, StringLength(160, MinimumLength = 2)] string NombreRazonSocial,
    [Required, RegularExpression("^(CEDULA|JURIDICA)$")] string TipoIdentificacion,
    [Required, StringLength(20)] string Identificacion,
    [Required, RegularExpression("^[0-9]{6}$", ErrorMessage = "La actividad económica debe tener seis dígitos.")] string CodigoActividad,
    [Required, RegularExpression("^[1-7]$")] string Provincia,
    [Required, RegularExpression("^[1-7][0-9]{2}$")] string Canton,
    [Required, RegularExpression("^[1-7][0-9]{4}$")] string Distrito,
    [Required, StringLength(4)] string CodigoPaisTelefono,
    [Required, StringLength(30)] string Telefono,
    [Required, StringLength(150)] string Correo,
    [StringLength(100)] string? NombreComercial = null,
    [StringLength(300)] string? OtrasSenas = null,
    int? VersionEsperada = null) : IValidatableObject
{
    public DatosPerfilFiscal Normalizar() => this with
    {
        NombreRazonSocial = Regex.Replace((NombreRazonSocial ?? "").Trim(), @"\s+", " "),
        NombreComercial = string.IsNullOrWhiteSpace(NombreComercial) ? null : NombreComercial.Trim(),
        Identificacion = Regex.Replace(Identificacion ?? "", @"[\s-]", "").ToUpperInvariant(),
        CodigoPaisTelefono = (CodigoPaisTelefono ?? "").Trim().TrimStart('+'),
        Telefono = Regex.Replace(Telefono ?? "", @"[\s()\-]", ""),
        Correo = (Correo ?? "").Trim().ToLowerInvariant(),
        OtrasSenas = string.IsNullOrWhiteSpace(OtrasSenas) ? null : OtrasSenas.Trim()
    };

    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        var d = Normalizar();
        if (TipoIdentificacion == "CEDULA" && !Regex.IsMatch(d.Identificacion, "^[1-9][0-9]{8}$"))
            yield return new("La cédula física debe tener nueve dígitos y no empezar con cero.", [nameof(Identificacion)]);
        if (TipoIdentificacion == "JURIDICA" && !Regex.IsMatch(d.Identificacion, "^[1-9][0-9]{3}[A-Z0-9]{6}$"))
            yield return new("La cédula jurídica debe tener diez caracteres: cuatro dígitos y seis caracteres alfanuméricos.", [nameof(Identificacion)]);
        if (TipoIdentificacion == "CEDULA" && !Regex.IsMatch(d.NombreRazonSocial, @"^[\p{L}\p{M}][\p{L}\p{M} .'’\-]+$"))
            yield return new("El nombre de una persona física admite letras, espacios, guiones y apóstrofes; no números.", [nameof(NombreRazonSocial)]);
        if (!Regex.IsMatch(d.CodigoPaisTelefono, "^[1-9][0-9]{0,2}$") || !Regex.IsMatch(d.Telefono, "^[0-9]{8,20}$"))
            yield return new("Indique el código de país y un teléfono de entre 8 y 20 dígitos.", [nameof(Telefono)]);
        if (!new EmailAddressAttribute().IsValid(d.Correo) || d.Correo.Any(char.IsWhiteSpace))
            yield return new("El correo de facturación no es válido.", [nameof(Correo)]);
        if (CodigoActividad == "000000")
            yield return new("Indique un código de actividad económica distinto de cero.", [nameof(CodigoActividad)]);
    }
}

public sealed record PerfilFiscalDto(int IdPerfilFiscal, int IdCliente, string NombreRazonSocial, string? NombreComercial,
    string TipoIdentificacion, string Identificacion, string CodigoActividad, string Provincia, string ProvinciaNombre,
    string Canton, string CantonNombre, string Distrito, string DistritoNombre, string? OtrasSenas,
    string CodigoPaisTelefono, string Telefono, string Correo, DateTime FechaRegistroUtc);
public sealed record UnidadTerritorial(string Codigo, string Nombre);
public sealed record SolicitudPreferenciaFactura(
    [RegularExpression("^(NORMAL|ELECTRONICA_SIMULADA)$")] string Modalidad = "NORMAL",
    int? IdPerfilFiscal = null);
public sealed record PreferenciaFacturaReservaDto(string Modalidad, int? IdPerfilFiscal);
public sealed record EmisorComprobante(string? NombreHotel, string? Identificacion, string? Telefono, string? Correo, string? Direccion);
public sealed record PagoComprobante(string TipoMovimiento, string Metodo, decimal Monto, DateTime Fecha);
public sealed record DatosComprobanteDto(string Modalidad, string IdentificadorPublico, PerfilFiscalDto? PerfilFiscal,
    EmisorComprobante? Emisor, List<PagoComprobante> Pagos, DateTime? FechaEmisionUtc);

// Fila de lectura SQL; los JSON son instantáneas internas, nunca cadenas de conexión ni secretos.
public sealed class FilaDatosComprobante
{
    public string Modalidad { get; init; } = "ELECTRONICA_SIMULADA";
    public string IdentificadorPublico { get; init; } = "";
    public string? PerfilFiscalJson { get; init; }
    public string? EmisorJson { get; init; }
    public string? PagosJson { get; init; }
    public DateTime? FechaEmisionUtc { get; init; }
}
