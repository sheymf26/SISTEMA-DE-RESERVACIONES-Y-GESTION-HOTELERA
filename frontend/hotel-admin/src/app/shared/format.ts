import { Pipe, PipeTransform } from '@angular/core';
import { HttpParams } from '@angular/common/http';

const colones = new Intl.NumberFormat('es-CR', {
  style: 'currency',
  currency: 'CRC',
  maximumFractionDigits: 2,
});

// Monto en colones: {{ total | crc }}
@Pipe({ name: 'crc', standalone: true })
export class CrcPipe implements PipeTransform {
  transform(value: number | null | undefined): string {
    return value == null ? '—' : colones.format(value);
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

export function today(): string {
  return isoDate(new Date());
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
