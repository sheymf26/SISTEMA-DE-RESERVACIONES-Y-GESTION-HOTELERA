// DECIMAL(12,2) de res.Pago; el navegador solo valida entrada, la API vuelve a validarla.
export const MAX_MONEY = 9_999_999_999.99;

export function positiveMoneyError(value: number): string | null {
  return moneyError(value, false);
}

export function nonNegativeMoneyError(value: number): string | null {
  return moneyError(value, true);
}

function moneyError(value: number, allowZero: boolean): string | null {
  if (!Number.isFinite(value)) return 'Indica un monto numérico válido.';
  if (value < 0 || (!allowZero && value === 0)) return allowZero ? 'El monto no puede ser negativo.' : 'El monto debe ser mayor que cero.';
  if (value > MAX_MONEY) return 'El monto supera el límite numérico permitido.';
  if (Math.abs(value * 100 - Math.round(value * 100)) > 0.000001)
    return 'El monto admite como máximo dos decimales.';
  return null;
}
