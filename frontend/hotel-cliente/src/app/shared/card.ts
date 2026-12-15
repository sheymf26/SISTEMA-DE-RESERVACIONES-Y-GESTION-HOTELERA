import { t } from '../core/i18n/idioma';

// Validación local de la tarjeta (la API vuelve a validar todo en la pasarela simulada)

export type MarcaTarjeta = 'VISA' | 'MASTERCARD' | 'AMEX' | null;

export function soloDigitos(valor: string): string {
  return (valor ?? '').replace(/\D/g, '');
}

export function marca(numero: string): MarcaTarjeta {
  const n = soloDigitos(numero);
  if (n.startsWith('4')) return 'VISA';
  if (/^3[47]/.test(n)) return 'AMEX';
  if (/^5[1-5]/.test(n)) return 'MASTERCARD';
  const seis = Number(n.slice(0, 6));
  if (n.length >= 6 && seis >= 222100 && seis <= 272099) return 'MASTERCARD';
  return null;
}

// Visa y Mastercard: 16 dígitos (4 bloques de 4); American Express: 15
export function largoTarjeta(numero: string): number {
  return /^3[47]/.test(soloDigitos(numero)) ? 15 : 16;
}

export function largoCvv(numero: string): number {
  return marca(numero) === 'AMEX' ? 4 : 3;
}

export function luhn(numero: string): boolean {
  const n = soloDigitos(numero);
  if (n.length !== largoTarjeta(n)) return false;
  let suma = 0;
  for (let i = 0; i < n.length; i++) {
    let d = Number(n[n.length - 1 - i]);
    if (i % 2 === 1) { d *= 2; if (d > 9) d -= 9; }
    suma += d;
  }
  return suma % 10 === 0;
}

// Agrupa en bloques de 4 (American Express: 4-6-5)
export function formatearNumero(valor: string): string {
  const d = soloDigitos(valor);
  const n = d.slice(0, largoTarjeta(d));
  if (/^3[47]/.test(n)) return [n.slice(0, 4), n.slice(4, 10), n.slice(10, 15)].filter(Boolean).join(' ');
  return n.replace(/(.{4})/g, '$1 ').trim();
}

// 'MM/AA' -> [mes, año completo] o null
export function leerVencimiento(valor: string): [number, number] | null {
  const m = /^(\d{2})\s*\/\s*(\d{2})$/.exec((valor ?? '').trim());
  if (!m) return null;
  const mes = Number(m[1]);
  if (mes < 1 || mes > 12) return null;
  return [mes, 2000 + Number(m[2])];
}

export function formatearVencimiento(valor: string): string {
  const n = soloDigitos(valor).slice(0, 4);
  return n.length > 2 ? `${n.slice(0, 2)}/${n.slice(2)}` : n;
}

export function errorTarjeta(titular: string, numero: string, vence: string, cvv: string, hoy = new Date()): string | null {
  if (!titular.trim()) return t('Indica el nombre como aparece en la tarjeta.');
  const tipo = marca(numero);
  if (!luhn(numero)) return t('Revisa el número de la tarjeta.');
  if (!tipo) return t('Solo se aceptan Visa, Mastercard o American Express.');
  const v = leerVencimiento(vence);
  if (!v) return t('Indica el vencimiento como MM/AA.');
  const [mes, anio] = v;
  if (anio < hoy.getFullYear() || (anio === hoy.getFullYear() && mes < hoy.getMonth() + 1)) return t('La tarjeta está vencida.');
  if (soloDigitos(cvv).length !== largoCvv(numero))
    return tipo === 'AMEX' ? t('El código de seguridad tiene 4 dígitos.') : t('El código de seguridad tiene 3 dígitos.');
  return null;
}
