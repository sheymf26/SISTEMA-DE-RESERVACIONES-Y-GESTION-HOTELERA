import { digitsLabel, phoneLengthProblem } from './phone-countries';
// Validación de entrada; disponibilidad, permisos y cálculos siguen siendo autoridad de la API/SQL.
export const cleanText = (value: string | null | undefined): string => (value ?? '').normalize('NFC').trim().replace(/\s+/g, ' ');
export const normalizePhone = (value: string | null | undefined): string | null => value?.trim().replace(/[\s()\-]/g, '') || null;
export const normalizeId = (value: string | null | undefined): string => (value ?? '').trim().replace(/[\s-]/g, '').toUpperCase();
export function passwordError(value: string): string | null {
  return value.length >= 8 && value.length <= 128 && /\p{L}/u.test(value) && /\p{Nd}/u.test(value) ? null : 'La contraseña debe tener entre 8 y 128 caracteres e incluir letras y números.';
}
export function textError(value: string | null | undefined, label: string, max: number, required = true): string | null {
  const text = cleanText(value);
  if (!text) return required ? `Indica ${label}.` : null;
  return text.length > max ? `${label}: el máximo es de ${max} caracteres.` : null;
}
export function nameError(value: string, label = 'el nombre', max = 60): string | null {
  return textError(value, label, max) ?? (/^[\p{L}][\p{L}\p{M}]*(?:[ .'’ʼ-]+[\p{L}][\p{L}\p{M}]*)*\.?$/u.test(cleanText(value)) ? null : `${label}: usa letras, espacios, guiones o apóstrofes; no números.`);
}
export function emailError(value: string | null | undefined, required = true): string | null {
  const email = value?.trim() ?? '';
  if (!email) return required ? 'Indica el correo.' : null;
  return email.length <= 150 && /^[^\s@.]+(?:\.[^\s@.]+)*@[^\s@.]+(?:\.[^\s@.]+)+$/.test(email) ? null : 'El correo no es válido.';
}
export function phoneError(value: string | null | undefined): string | null {
  const phone = normalizePhone(value);
  if (!phone) return null;
  if (!/^(?:[0-9]{8}|\+[1-9][0-9]{7,14}|[1-9][0-9]{8,14})$/.test(phone)) return 'Indica un teléfono de 8 a 15 dígitos; puedes usar + y el código de país.';
  const country = phoneLengthProblem(phone);
  return country ? `El teléfono de ${country.name} debe tener ${digitsLabel(country)}.` : null;
}
export function identificationError(type: string | null, value: string | null | undefined, optional = false): string | null {
  const id = normalizeId(value);
  if (!id && optional) return null;
  if (type === 'CEDULA') return /^[1-9][0-9]{8}$/.test(id) ? null : 'La cédula física debe tener nueve dígitos y no empezar con cero.';
  if (type === 'DIMEX') return /^[1-9][0-9]{10,11}$/.test(id) ? null : 'El DIMEX debe tener 11 o 12 dígitos y no empezar con cero.';
  if (type === 'PASAPORTE') return /^[A-Z0-9]{5,20}$/.test(id) ? null : 'El pasaporte debe tener de 5 a 20 letras o números.';
  return 'Elige el tipo de identificación.';
}
export interface ContactInput { nombre: string; apellidos: string; correo: string; telefono: string | null }
export function contactError(d: ContactInput): string | null { return nameError(d.nombre) ?? nameError(d.apellidos, 'los apellidos', 100) ?? emailError(d.correo) ?? phoneError(d.telefono); }
export function normalizeContact<T extends ContactInput>(d: T): T { return { ...d, nombre: cleanText(d.nombre), apellidos: cleanText(d.apellidos), correo: d.correo.trim().toLowerCase(), telefono: normalizePhone(d.telefono) }; }
export function integerError(value: number | null, label: string, min: number, max: number): string | null {
  return typeof value === 'number' && Number.isSafeInteger(value) && value >= min && value <= max ? null : `${label}: indica un número entero entre ${min} y ${max}.`;
}
export function decimalError(value: number, label: string, min: number, max: number, scale = 2): string | null {
  if (typeof value !== 'number' || !Number.isFinite(value)) return `${label}: indica un número válido.`;
  if (value < min || value > max) return `${label}: el valor debe estar entre ${min} y ${max}.`;
  return Math.abs(value * 10 ** scale - Math.round(value * 10 ** scale)) > 0.000001 ? `${label}: admite como máximo ${scale} decimales.` : null;
}
export function validDate(value: string): boolean {
  if (!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value) || value < '0001-01-01') return false;
  const d = new Date(value + 'T12:00:00Z');
  return Number.isFinite(d.getTime()) && d.toISOString().slice(0, 10) === value;
}
export function dateRangeError(start: string, end: string, inclusive = false): string | null {
  if (!validDate(start) || !validDate(end)) return 'Indica fechas válidas de inicio y fin.';
  return (inclusive ? end < start : end <= start) ? (inclusive ? 'La fecha final no puede ser anterior a la inicial.' : 'La salida debe ser posterior a la entrada.') : null;
}
