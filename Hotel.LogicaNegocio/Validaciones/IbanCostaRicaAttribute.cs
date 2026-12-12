using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Validaciones;

// Solo valida cuentas nuevas o modificadas. No consulta bancos ni altera cuentas históricas.
public sealed class IbanCostaRicaAttribute : ValidationAttribute
{
    public IbanCostaRicaAttribute() => ErrorMessage = "El IBAN debe tener CR, 20 dígitos y dígitos de control válidos.";

    public override bool IsValid(object? value)
    {
        if (value is null || value is string { Length: 0 }) return true;
        if (value is not string texto) return false;
        var iban = new string(texto.Where(c => !char.IsWhiteSpace(c)).ToArray()).ToUpperInvariant();
        if (iban.Length != 22 || !iban.StartsWith("CR", StringComparison.Ordinal) ||
            iban.Skip(2).Any(c => c is < '0' or > '9')) return false;

        // ISO 7064 MOD 97-10: mover país y dígitos verificadores al final.
        var resto = 0;
        foreach (var c in iban[4..] + "1227" + iban[2..4])
            resto = (resto * 10 + (c - '0')) % 97;
        return resto == 1;
    }
}
