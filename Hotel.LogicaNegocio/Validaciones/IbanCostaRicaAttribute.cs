using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Validaciones;

// Solo valida cuentas nuevas o modificadas. No consulta bancos ni altera cuentas históricas.
public sealed class IbanCostaRicaAttribute : ValidationAttribute
{
    public IbanCostaRicaAttribute() => ErrorMessage = "El IBAN debe ser CR seguido de 20 dígitos.";

    public override bool IsValid(object? value)
    {
        if (value is null || value is string { Length: 0 }) return true;
        if (value is not string texto) return false;
        var iban = new string(texto.Where(c => !char.IsWhiteSpace(c)).ToArray()).ToUpperInvariant();
        //Proyecto de presentación: basta con CR + 20 dígitos (no se revisan los dígitos de control)
        return iban.Length == 22 && iban.StartsWith("CR", StringComparison.Ordinal) && iban.Skip(2).All(c => c is >= '0' and <= '9');
    }
}
