import { locale } from '../core/i18n/idioma';

// Montos y fechas con el formato del idioma elegido (es-CR o en-US); la moneda siempre es colones

const numeros = new Map<string, Intl.NumberFormat>();

export function money(value: number | null | undefined): string {
  const l = locale();
  let f = numeros.get(l);
  if (!f) numeros.set(l, (f = new Intl.NumberFormat(l, { minimumFractionDigits: 2, maximumFractionDigits: 2 })));
  return '₡' + f.format(value ?? 0);
}

// Fecha sin hora 'AAAA-MM-DD' (no se convierte de zona: es un día del hotel)
export function day(value: string | null | undefined, opciones: Intl.DateTimeFormatOptions = { day: 'numeric', month: 'short', year: 'numeric' }): string {
  if (!value) return '';
  const [y, m, d] = value.slice(0, 10).split('-').map(Number);
  return new Intl.DateTimeFormat(locale(), { ...opciones, timeZone: 'UTC' }).format(new Date(Date.UTC(y, m - 1, d)));
}

// Fecha y hora que manda la API (sin zona): se muestra tal cual llega
export function dateTime(value: string | null | undefined): string {
  if (!value) return '';
  const fecha = new Date(value.endsWith('Z') || /[+-]\d\d:\d\d$/.test(value) ? value : value + 'Z');
  const local = !(value.endsWith('Z') || /[+-]\d\d:\d\d$/.test(value));
  return new Intl.DateTimeFormat(locale(), {
    day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit',
    timeZone: local ? 'UTC' : 'America/Costa_Rica',
  }).format(fecha);
}

// Hoy en Costa Rica (UTC-6) como 'AAAA-MM-DD'
export function todayCr(offsetDays = 0): string {
  const ahora = new Date(Date.now() - 6 * 3600_000 + offsetDays * 86400_000);
  return ahora.toISOString().slice(0, 10);
}

export function addDays(date: string, days: number): string {
  const [y, m, d] = date.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + days)).toISOString().slice(0, 10);
}

export function nights(entrada: string, salida: string): number {
  const a = Date.parse(entrada + 'T00:00:00Z');
  const b = Date.parse(salida + 'T00:00:00Z');
  return Math.max(0, Math.round((b - a) / 86400_000));
}
