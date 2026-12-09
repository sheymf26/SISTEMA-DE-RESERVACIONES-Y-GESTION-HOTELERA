import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';

export interface HotelInfo {
  nombreHotel: string;
  telefono: string | null;
  correo: string | null;
  direccion: string | null;
  logoArchivo: string | null;
  tieneLogo: boolean;
  fechaModificacion: string;
  modificadoPor: string | null;
}
export interface HotelData {
  nombreHotel: string;
  telefono: string | null;
  correo: string | null;
  direccion: string | null;
}
export interface Parameter {
  clave: string;
  valor: number;
  descripcion: string;
  categoria: string | null;
  sensible: boolean;
  valorMinimo: number | null;
  valorMaximo: number | null;
  solicitudPendiente: string | null;
}
// aplicado = false: quedó la solicitud idSolicitud para el Jefe General
export interface ParameterResult {
  aplicado: boolean;
  idSolicitud: number | null;
  parametro: Parameter;
}
export interface ServiceHours {
  servicio: string;
  horaApertura: string | null;
  horaCierre: string | null;
  activo: boolean;
  fechaModificacion: string | null;
  abiertoAhora: boolean;
}
export interface EmailPreference {
  tipo: string;
  descripcion: string;
  activa: boolean;
  fechaModificacion: string | null;
}
export interface CancellationPolicy {
  nombre: string;
  horasMinimas: number;
  porcentajePenalizacion: number;
}
export interface Season {
  idTemporada: number;
  nombre: string;
  tipo: string;
  fechaInicio: string;
  fechaFin: string;
  porcentajeAjuste: number;
  activa: boolean;
}
export type SeasonData = Omit<Season, 'idTemporada' | 'activa'>;
export interface Promotion {
  idDescuento: number;
  codigo: string | null;
  nombre: string;
  clase: string;
  tipo: string;
  valor: number;
  aplicaA: string;
  fechaInicio: string | null;
  fechaFin: string | null;
  idTemporada: number | null;
  temporada: string | null;
  minNoches: number | null;
  usosMaximos: number | null;
  usosVigentes: number;
  activo: boolean;
}
export type PromotionData = Omit<Promotion, 'idDescuento' | 'temporada' | 'usosVigentes' | 'activo'>;

export const SERVICE_LABELS: Record<string, string> = {
  RECEPCION: 'Recepción',
  RESTAURANTE: 'Restaurante',
  COCTELERIA: 'Coctelería',
  SERVICIO_HABITACION: 'Servicio a la habitación',
  PISCINA: 'Piscina',
  PARQUEO: 'Parqueo',
};

@Injectable({ providedIn: 'root' })
export class SettingsApiService {
  private readonly http = inject(HttpClient);

  hotel() {
    return this.http.get<HotelInfo>('/api/configuracion/hotel');
  }
  saveHotel(data: HotelData) {
    return this.http.put<HotelInfo>('/api/configuracion/hotel', data);
  }
  uploadLogo(file: File) {
    const form = new FormData();
    form.append('archivo', file);
    return this.http.post<HotelInfo>('/api/configuracion/hotel/logo', form);
  }
  logo() {
    return this.http.get('/api/configuracion/hotel/logo', { responseType: 'blob' });
  }
  parameters(categoria: string | null = null) {
    return this.http.get<Parameter[]>('/api/configuracion/parametros', { params: queryParams({ categoria }) });
  }
  saveParameter(clave: string, valor: number, motivo: string | null) {
    return this.http.put<ParameterResult>(`/api/configuracion/parametros/${encodeURIComponent(clave)}`, { valor, motivo });
  }
  hours() {
    return this.http.get<ServiceHours[]>('/api/configuracion/horarios');
  }
  saveHours(servicio: string, horaApertura: string, horaCierre: string, activo: boolean) {
    return this.http.put<ServiceHours[]>(`/api/configuracion/horarios/${servicio}`, { horaApertura, horaCierre, activo });
  }
  emails() {
    return this.http.get<EmailPreference[]>('/api/configuracion/notificaciones');
  }
  saveEmail(tipo: string, activa: boolean) {
    return this.http.put<EmailPreference[]>(`/api/configuracion/notificaciones/${tipo}`, { activa });
  }
  policies() {
    return this.http.get<CancellationPolicy[]>('/api/politicas-cancelacion');
  }
  seasons() {
    return this.http.get<Season[]>('/api/temporadas');
  }
  saveSeason(id: number | null, data: SeasonData) {
    return id ? this.http.put<void>(`/api/temporadas/${id}`, data) : this.http.post<unknown>('/api/temporadas', data);
  }
  setSeasonActive(id: number, activo: boolean) {
    return this.http.patch<void>(`/api/temporadas/${id}/estado`, { activo });
  }
  promotions() {
    return this.http.get<Promotion[]>('/api/descuentos', { params: queryParams({ incluirInactivos: true }) });
  }
  savePromotion(id: number | null, data: PromotionData) {
    return id ? this.http.put<void>(`/api/descuentos/${id}`, data) : this.http.post<unknown>('/api/descuentos', data);
  }
  setPromotionActive(id: number, activo: boolean) {
    return this.http.patch<void>(`/api/descuentos/${id}/estado`, { activo });
  }
}
