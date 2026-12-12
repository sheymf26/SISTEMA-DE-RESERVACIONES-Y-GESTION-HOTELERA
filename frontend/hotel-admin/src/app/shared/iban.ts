export function normalizeIban(value: string | null | undefined): string | null {
  return value?.replace(/\s+/g, '').toUpperCase() || null;
}

export function isValidCostaRicaIban(value: string | null | undefined): boolean {
  const iban = normalizeIban(value);
  if (!iban || !/^CR\d{20}$/.test(iban)) return false;
  let remainder = 0;
  for (const digit of iban.slice(4) + '1227' + iban.slice(2, 4))
    remainder = (remainder * 10 + Number(digit)) % 97;
  return remainder === 1;
}

export function formatIban(value: string | null | undefined): string {
  return normalizeIban(value)?.match(/.{1,4}/g)?.join(' ') ?? '';
}
