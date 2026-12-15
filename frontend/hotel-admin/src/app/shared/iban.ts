export function normalizeIban(value: string | null | undefined): string | null {
  return value?.replace(/\s+/g, '').toUpperCase() || null;
}

export function isValidCostaRicaIban(value: string | null | undefined): boolean {
  const iban = normalizeIban(value);
  // Presentación: basta con CR + 20 dígitos (sin revisar los dígitos de control)
  return !!iban && /^CR\d{20}$/.test(iban);
}

export function formatIban(value: string | null | undefined): string {
  return normalizeIban(value)?.match(/.{1,4}/g)?.join(' ') ?? '';
}
