using System.ComponentModel.DataAnnotations;

namespace Hotel.LogicaNegocio.Validaciones;

// Los importes de res.Pago y las devoluciones se almacenan en DECIMAL(12,2).
[AttributeUsage(AttributeTargets.Parameter | AttributeTargets.Property)]
public sealed class MontoPositivoAttribute : ValidationAttribute
{
    public const decimal Maximo = 9_999_999_999.99m;
    public bool PermiteCero { get; set; }

    protected override ValidationResult? IsValid(object? value, ValidationContext context)
    {
        if (value is null) return ValidationResult.Success;
        if (value is not decimal monto)
            return new ValidationResult("Indique un monto numérico válido.");
        if (monto < 0 || (!PermiteCero && monto == 0))
            return new ValidationResult(PermiteCero ? "El monto no puede ser negativo." : "El monto debe ser mayor que cero.");
        if (monto > Maximo)
            return new ValidationResult("El monto supera el límite numérico permitido.");
        if (decimal.Round(monto, 2) != monto)
            return new ValidationResult("El monto admite como máximo dos decimales.");
        return ValidationResult.Success;
    }
}
