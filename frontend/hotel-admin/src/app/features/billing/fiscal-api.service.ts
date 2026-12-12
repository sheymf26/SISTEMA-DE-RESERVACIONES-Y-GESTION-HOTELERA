import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';

export type InvoiceMode = 'NORMAL' | 'ELECTRONICA_SIMULADA';
export interface InvoicePreference { modalidad: InvoiceMode; idPerfilFiscal: number | null }
export interface FiscalData {
  nombreRazonSocial: string; nombreComercial: string | null; tipoIdentificacion: 'CEDULA' | 'JURIDICA';
  identificacion: string; codigoActividad: string; provincia: string; canton: string; distrito: string;
  otrasSenas: string | null; codigoPaisTelefono: string; telefono: string; correo: string; versionEsperada: number | null;
}
export interface FiscalProfile extends Omit<FiscalData, 'versionEsperada'> {
  idPerfilFiscal: number; idCliente: number; provinciaNombre: string; cantonNombre: string; distritoNombre: string; fechaRegistroUtc: string;
}
export interface TerritorialUnit { codigo: string; nombre: string }

export function normalizeFiscal(data: FiscalData): FiscalData {
  return { ...data, nombreRazonSocial: data.nombreRazonSocial.trim().replace(/\s+/g, ' '),
    nombreComercial: data.nombreComercial?.trim() || null, identificacion: data.identificacion.replace(/[\s-]/g, '').toUpperCase(),
    codigoPaisTelefono: data.codigoPaisTelefono.trim().replace(/^\+/, ''), telefono: data.telefono.replace(/[\s()\-]/g, ''),
    correo: data.correo.trim().toLowerCase(), otrasSenas: data.otrasSenas?.trim() || null };
}
export function fiscalError(value: FiscalData): string | null {
  const d = normalizeFiscal(value);
  if (!['CEDULA', 'JURIDICA'].includes(d.tipoIdentificacion)) return 'Elige identificación física o jurídica.';
  if (d.nombreRazonSocial.length < 2 || d.nombreRazonSocial.length > 160) return 'Indica un nombre o razón social de 2 a 160 caracteres.';
  if (d.tipoIdentificacion === 'CEDULA' && !/^[1-9][0-9]{8}$/.test(d.identificacion)) return 'La cédula física debe tener nueve dígitos y no empezar con cero.';
  if (d.tipoIdentificacion === 'CEDULA' && !/^[\p{L}\p{M}][\p{L}\p{M} .'’\-]+$/u.test(d.nombreRazonSocial)) return 'El nombre de una persona física no admite números.';
  if (d.tipoIdentificacion === 'JURIDICA' && !/^[1-9][0-9]{3}[A-Z0-9]{6}$/.test(d.identificacion)) return 'La cédula jurídica debe tener cuatro dígitos y seis caracteres alfanuméricos.';
  if (!/^[0-9]{6}$/.test(d.codigoActividad) || d.codigoActividad === '000000') return 'Indica un código de actividad económica de seis dígitos, distinto de cero.';
  if (!d.provincia || !d.canton || !d.distrito || !d.canton.startsWith(d.provincia) || !d.distrito.startsWith(d.canton)) return 'Selecciona provincia, cantón y distrito.';
  if (!/^[1-9][0-9]{0,2}$/.test(d.codigoPaisTelefono) || !/^[0-9]{8,20}$/.test(d.telefono)) return 'Indica el código de país y un teléfono de 8 a 20 dígitos.';
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(d.correo)) return 'El correo de facturación no es válido.';
  return null;
}

@Injectable({ providedIn: 'root' })
export class FiscalApiService {
  private readonly http = inject(HttpClient);
  territory(provincia?: string, canton?: string) {
    return this.http.get<TerritorialUnit[]>('/api/territorio-fiscal', { params: { ...(provincia ? { provincia } : {}), ...(canton ? { canton } : {}) } });
  }
  profile(client: number, version?: number | null) {
    return this.http.get<FiscalProfile | null>(`/api/clientes/${client}/datos-fiscales`, { params: version ? { version } : {} });
  }
  save(client: number, data: FiscalData) { return this.http.put<FiscalProfile>(`/api/clientes/${client}/datos-fiscales`, normalizeFiscal(data)); }
  preference(reservation: number, data: InvoicePreference) {
    return this.http.put<InvoicePreference>(`/api/reservas/${reservation}/facturacion`, data);
  }
}
