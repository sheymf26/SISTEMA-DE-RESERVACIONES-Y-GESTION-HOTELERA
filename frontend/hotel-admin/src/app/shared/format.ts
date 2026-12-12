import { Pipe, PipeTransform } from '@angular/core';
import { HttpParams } from '@angular/common/http';
import { normalizePhone } from './validation';

const colones = new Intl.NumberFormat('es-CR', {
  style: 'currency',
  currency: 'CRC',
  maximumFractionDigits: 2,
});

// Monto en colones: {{ total | crc }}
@Pipe({ name: 'crc', standalone: true })
export class CrcPipe implements PipeTransform {
  transform(value: number | null | undefined): string {
    return value == null || !Number.isFinite(value) ? '—' : colones.format(value);
  }
}

// Formato exclusivamente visual; nunca se utiliza como valor para guardar.
@Pipe({ name: 'phone', standalone: true })
export class PhonePipe implements PipeTransform {
  transform(value: string | null | undefined): string {
    const phone = normalizePhone(value);
    if (!phone) return 'Sin teléfono';
    if (/^[0-9]{8}$/.test(phone)) return phone.slice(0, 4) + ' ' + phone.slice(4);
    const cr = phone.match(/^(\+?506)([0-9]{4})([0-9]{4})$/);
    return cr ? `${cr[1]} ${cr[2]} ${cr[3]}` : phone;
  }
}

// Fecha local en formato yyyy-MM-dd (DateOnly de la API)
export function isoDate(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

export function addDays(value: string, days: number): string {
  const [y, m, d] = value.split('-').map(Number);
  return isoDate(new Date(y, m - 1, d + days));
}

// Solo para campos cuyo contrato declara UTC: DATETIME2 puede llegar sin sufijo de zona.
// No usar con DateOnly ni con las fechas operativas locales de Costa Rica.
export function utcInstant(value: string): string {
  return /(?:Z|[+-]\d{2}:\d{2})$/i.test(value) ? value : `${value}Z`;
}

export function today(): string {
  const parts = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Costa_Rica', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date());
  return ['year', 'month', 'day'].map(key => parts.find(p => p.type === key)!.value).join('-');
}

// Arma HttpParams omitiendo valores vacíos
export function queryParams(
  values: Record<string, string | number | boolean | null | undefined>,
): HttpParams {
  let params = new HttpParams();
  for (const [key, value] of Object.entries(values)) {
    if (value !== null && value !== undefined && value !== '')
      params = params.set(key, String(value).trim());
  }
  return params;
}

// Descarga un Blob recibido de la API con el nombre indicado
export function saveBlob(blob: Blob, name: string): void {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
