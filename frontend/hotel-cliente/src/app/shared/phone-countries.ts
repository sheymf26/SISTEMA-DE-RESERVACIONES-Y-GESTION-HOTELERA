// Códigos telefónicos por país (lista local: no depende de internet ni de servicios externos).
// min/max = dígitos del número nacional, sin el código de país.
// Costa Rica se guarda con sus 8 dígitos (como los datos existentes); los demás como +código y número.

export interface PhoneCountry {
  readonly iso: string;
  readonly dial: string;
  readonly name: string;
  readonly nameEn: string;
  readonly min: number;
  readonly max: number;
}

export const DEFAULT_COUNTRY = 'CR';
export const OTHER_COUNTRY = 'OTRO';

export const PHONE_COUNTRIES: readonly PhoneCountry[] = [
  { iso: 'CR', dial: '506', name: 'Costa Rica', nameEn: 'Costa Rica', min: 8, max: 8 },
  // Centroamérica y el Caribe
  { iso: 'NI', dial: '505', name: 'Nicaragua', nameEn: 'Nicaragua', min: 8, max: 8 },
  { iso: 'PA', dial: '507', name: 'Panamá', nameEn: 'Panama', min: 7, max: 8 },
  { iso: 'HN', dial: '504', name: 'Honduras', nameEn: 'Honduras', min: 8, max: 8 },
  { iso: 'SV', dial: '503', name: 'El Salvador', nameEn: 'El Salvador', min: 8, max: 8 },
  { iso: 'GT', dial: '502', name: 'Guatemala', nameEn: 'Guatemala', min: 8, max: 8 },
  { iso: 'BZ', dial: '501', name: 'Belice', nameEn: 'Belize', min: 7, max: 7 },
  { iso: 'CU', dial: '53', name: 'Cuba', nameEn: 'Cuba', min: 8, max: 8 },
  // Norteamérica (+1 incluye EE. UU., Canadá, Puerto Rico y República Dominicana)
  { iso: 'US', dial: '1', name: 'Estados Unidos / Canadá', nameEn: 'United States / Canada', min: 10, max: 10 },
  { iso: 'MX', dial: '52', name: 'México', nameEn: 'Mexico', min: 10, max: 10 },
  // Sudamérica
  { iso: 'CO', dial: '57', name: 'Colombia', nameEn: 'Colombia', min: 10, max: 10 },
  { iso: 'VE', dial: '58', name: 'Venezuela', nameEn: 'Venezuela', min: 10, max: 10 },
  { iso: 'EC', dial: '593', name: 'Ecuador', nameEn: 'Ecuador', min: 8, max: 9 },
  { iso: 'PE', dial: '51', name: 'Perú', nameEn: 'Peru', min: 8, max: 9 },
  { iso: 'BO', dial: '591', name: 'Bolivia', nameEn: 'Bolivia', min: 8, max: 8 },
  { iso: 'CL', dial: '56', name: 'Chile', nameEn: 'Chile', min: 9, max: 9 },
  { iso: 'AR', dial: '54', name: 'Argentina', nameEn: 'Argentina', min: 10, max: 11 },
  { iso: 'UY', dial: '598', name: 'Uruguay', nameEn: 'Uruguay', min: 8, max: 8 },
  { iso: 'PY', dial: '595', name: 'Paraguay', nameEn: 'Paraguay', min: 9, max: 9 },
  { iso: 'BR', dial: '55', name: 'Brasil', nameEn: 'Brazil', min: 10, max: 11 },
  // Europa
  { iso: 'ES', dial: '34', name: 'España', nameEn: 'Spain', min: 9, max: 9 },
  { iso: 'FR', dial: '33', name: 'Francia', nameEn: 'France', min: 9, max: 9 },
  { iso: 'DE', dial: '49', name: 'Alemania', nameEn: 'Germany', min: 10, max: 11 },
  { iso: 'IT', dial: '39', name: 'Italia', nameEn: 'Italy', min: 9, max: 10 },
  { iso: 'GB', dial: '44', name: 'Reino Unido', nameEn: 'United Kingdom', min: 10, max: 10 },
  { iso: 'NL', dial: '31', name: 'Países Bajos', nameEn: 'Netherlands', min: 9, max: 9 },
  { iso: 'PT', dial: '351', name: 'Portugal', nameEn: 'Portugal', min: 9, max: 9 },
  { iso: 'CH', dial: '41', name: 'Suiza', nameEn: 'Switzerland', min: 9, max: 9 },
  { iso: 'BE', dial: '32', name: 'Bélgica', nameEn: 'Belgium', min: 8, max: 9 },
  // Asia y Oceanía
  { iso: 'CN', dial: '86', name: 'China', nameEn: 'China', min: 11, max: 11 },
  { iso: 'JP', dial: '81', name: 'Japón', nameEn: 'Japan', min: 10, max: 10 },
  { iso: 'KR', dial: '82', name: 'Corea del Sur', nameEn: 'South Korea', min: 9, max: 10 },
  { iso: 'IN', dial: '91', name: 'India', nameEn: 'India', min: 10, max: 10 },
  { iso: 'IL', dial: '972', name: 'Israel', nameEn: 'Israel', min: 9, max: 9 },
  { iso: 'AU', dial: '61', name: 'Australia', nameEn: 'Australia', min: 9, max: 9 },
  // Cualquier otro: se escribe el número internacional completo con su código (hasta 15 dígitos, E.164)
  { iso: OTHER_COUNTRY, dial: '', name: 'Otro país', nameEn: 'Other country', min: 8, max: 15 },
];

export function phoneCountry(iso: string | null | undefined): PhoneCountry {
  return PHONE_COUNTRIES.find((c) => c.iso === iso) ?? PHONE_COUNTRIES[0];
}

// Valor guardado -> país y número nacional. Vacío = Costa Rica; hasta 8 dígitos sin + = Costa Rica
export function parsePhone(value: string | null | undefined): { iso: string; number: string } {
  const raw = (value ?? '').trim();
  const digits = raw.replace(/\D/g, '');
  if (!digits) return { iso: DEFAULT_COUNTRY, number: '' };
  if (!raw.startsWith('+'))
    return digits.length <= 8 ? { iso: DEFAULT_COUNTRY, number: digits } : { iso: OTHER_COUNTRY, number: digits };
  // El código más largo que coincida (por ejemplo +506 antes que +50x)
  const match = PHONE_COUNTRIES.filter((c) => c.dial && digits.startsWith(c.dial)).sort((a, b) => b.dial.length - a.dial.length)[0];
  return match ? { iso: match.iso, number: digits.slice(match.dial.length) } : { iso: OTHER_COUNTRY, number: digits };
}

// País y número -> valor a guardar (null si está vacío)
export function buildPhone(iso: string, number: string): string | null {
  const digits = number.replace(/\D/g, '');
  if (!digits) return null;
  const c = phoneCountry(iso);
  return c.iso === DEFAULT_COUNTRY ? digits : '+' + c.dial + digits;
}

// Solo dígitos y como máximo los del país
export function cleanPhoneNumber(iso: string, number: string): string {
  return number.replace(/\D/g, '').slice(0, phoneCountry(iso).max);
}

// Costa Rica se muestra 8888 8888
export function displayPhoneNumber(iso: string, number: string): string {
  return iso === DEFAULT_COUNTRY && number.length > 4 ? `${number.slice(0, 4)} ${number.slice(4)}` : number;
}

// null si está bien o vacío; si no, el país cuya cantidad de dígitos no se cumple
export function phoneLengthProblem(value: string | null | undefined): PhoneCountry | null {
  const { iso, number } = parsePhone(value);
  const c = phoneCountry(iso);
  if (!number) return null;
  return number.length < c.min || number.length > c.max ? c : null;
}

// Texto de ayuda: "8 dígitos" o "de 8 a 9 dígitos"
export function digitsLabel(c: PhoneCountry): string {
  return c.min === c.max ? `${c.min} dígitos` : `de ${c.min} a ${c.max} dígitos`;
}
