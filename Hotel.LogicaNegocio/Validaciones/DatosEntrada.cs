using System.ComponentModel.DataAnnotations;
using System.Text;
using System.Text.RegularExpressions;

namespace Hotel.LogicaNegocio.Validaciones;

// Solo entradas nuevas/modificadas; no recorre ni reescribe personas históricas.
public static class DatosEntrada
{
    public static string Texto(string? value) => Regex.Replace((value ?? "").Normalize(NormalizationForm.FormC).Trim(), @"\s+", " ");
    public static string Identificacion(string? value) => Regex.Replace(value ?? "", @"[\s-]", "").ToUpperInvariant();
    public static string? Telefono(string? value) => string.IsNullOrWhiteSpace(value) ? null : Regex.Replace(value.Trim(), @"[\s()\-]", "");
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class NombrePersonalAttribute : ValidationAttribute
{
    public NombrePersonalAttribute() => ErrorMessage = "El nombre personal admite letras, espacios, guiones y apóstrofes; no números.";
    public override bool IsValid(object? value) => value is null || (value is string s && Regex.IsMatch(DatosEntrada.Texto(s), @"^[\p{L}][\p{L}\p{M}]*(?:[ .'’ʼ-]+[\p{L}][\p{L}\p{M}]*)*\.?$"));
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class TelefonoContactoAttribute : ValidationAttribute
{
    public TelefonoContactoAttribute() => ErrorMessage = "Indique un teléfono de 8 a 15 dígitos; puede usar + y el código de país.";
    public override bool IsValid(object? value) => value is null || (value is string s && (DatosEntrada.Telefono(s) is not { } phone || Regex.IsMatch(phone, @"^(?:[0-9]{8}|\+[1-9][0-9]{7,14}|[1-9][0-9]{8,14})$")));
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class CorreoContactoAttribute : ValidationAttribute
{
    public CorreoContactoAttribute() => ErrorMessage = "El correo no es válido.";
    public override bool IsValid(object? value) => value is null || (value is string s && (string.IsNullOrWhiteSpace(s) || (s.Trim().Length <= 150 && Regex.IsMatch(s.Trim(), @"^[^\s@.]+(?:\.[^\s@.]+)*@[^\s@.]+(?:\.[^\s@.]+)+$"))));
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class IdentificacionPersonaAttribute : ValidationAttribute
{
    public bool Opcional { get; set; }
    protected override ValidationResult? IsValid(object? value, ValidationContext context)
    {
        var id = DatosEntrada.Identificacion(value as string);
        if (id.Length == 0 && Opcional) return ValidationResult.Success;
        var tipo = context.ObjectType.GetProperty("TipoIdentificacion")?.GetValue(context.ObjectInstance) as string;
        var (pattern, message) = tipo switch {
            "CEDULA" => (@"^[1-9][0-9]{8}$", "La cédula física debe tener nueve dígitos y no empezar con cero."),
            "DIMEX" => (@"^[1-9][0-9]{10,11}$", "El DIMEX debe tener 11 o 12 dígitos y no empezar con cero."),
            "PASAPORTE" => (@"^[A-Z0-9]{5,20}$", "El pasaporte debe tener de 5 a 20 letras o números."),
            _ => ("(?!)", "Indique el tipo de identificación.") };
        return Regex.IsMatch(id, pattern) ? ValidationResult.Success : new ValidationResult(message);
    }
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class FechaPosteriorAttribute(string inicio) : ValidationAttribute
{
    public bool PermiteIgual { get; set; }
    protected override ValidationResult? IsValid(object? value, ValidationContext context)
    {
        var start = context.ObjectType.GetProperty(inicio)?.GetValue(context.ObjectInstance);
        if (value is null || start is null) return ValidationResult.Success; // Required resuelve filtros opcionales.
        return value is DateOnly end && start is DateOnly begin && begin != default && end != default && (PermiteIgual ? end >= begin : end > begin)
            ? ValidationResult.Success : new ValidationResult(PermiteIgual ? "La fecha final no puede ser anterior a la inicial y ambas son obligatorias." : "La salida debe ser posterior a la entrada y ambas fechas son obligatorias.");
    }
}

[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class FechaValidaAttribute : ValidationAttribute
{
    public FechaValidaAttribute() => ErrorMessage = "Indique una fecha válida.";
    public override bool IsValid(object? value) => value is DateOnly date && date != default;
}
