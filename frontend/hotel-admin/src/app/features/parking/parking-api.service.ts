import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface ParkingPanel {
  totalEspacios: number;
  ocupados: number;
  disponibles: number;
  vehiculosEstacionados: number;
  incidentesHoy: number;
}
// Estado: DISPONIBLE, OCUPADO o INACTIVO
export interface ParkingSpace {
  idEspacio: number;
  codigo: string;
  zona: string | null;
  tipo: string;
  activo: boolean;
  estado: string;
  idEstancia: number | null;
  placa: string | null;
  tipoVehiculo: string | null;
  fechaEntrada: string | null;
  observaciones: string | null;
  idReserva: number | null;
  codigoReserva: string | null;
  estadoReserva: string | null;
  huesped: string | null;
  habitaciones: string | null;
}
export interface ParkingStay {
  idEstancia: number;
  idEspacio: number;
  espacio: string;
  placa: string;
  tipoVehiculo: string;
  fechaEntrada: string;
  fechaSalida: string | null;
  observaciones: string | null;
  idReserva: number;
  codigoReserva: string;
  huesped: string;
  registradoPor: string;
  salidaRegistradaPor: string | null;
}
export interface ParkingIncident {
  idIncidente: number;
  espacio: string;
  placa: string | null;
  tipo: string;
  descripcion: string;
  fechaIncidente: string;
  registradoPor: string;
}
export interface ParkingReservation {
  idReserva: number;
  codigoReserva: string;
  estado: string;
  fechaEntrada: string;
  fechaSalida: string;
  huesped: string;
  habitaciones: string | null;
  vehiculosDentro: number;
  // Placas que el titular anunció desde la app de huéspedes
  vehiculosAnunciados: string | null;
}
export interface SpaceData {
  codigo: string;
  zona: string | null;
  tipo: string;
  activo: boolean;
}
export interface EntryRequest {
  idEspacio: number;
  idReserva: number;
  placa: string;
  tipoVehiculo: string;
  observaciones: string | null;
}
export interface IncidentRequest {
  tipo: string;
  descripcion: string;
  idEspacio: number | null;
  idEstancia: number | null;
}

export const SPACE_TYPES = ['GENERAL', 'MOTOCICLETA', 'PREFERENCIAL'];
export const VEHICLE_TYPES = ['AUTOMOVIL', 'MOTOCICLETA', 'MICROBUS', 'PICKUP', 'OTRO'];
export const INCIDENT_TYPES = ['DANO', 'ROBO', 'ACCIDENTE', 'OBSTRUCCION', 'OTRO'];

@Injectable({ providedIn: 'root' })
export class ParkingApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<ParkingPanel>('/api/parqueo/panel');
  }
  spaces(soloDisponibles = false, incluirInactivos = false) {
    return this.http.get<ParkingSpace[]>('/api/parqueo/espacios', {
      params: queryParams({ soloDisponibles: soloDisponibles || null, incluirInactivos: incluirInactivos || null }),
    });
  }
  saveSpace(id: number | null, data: SpaceData) {
    return id
      ? this.http.put<ParkingSpace>(`/api/parqueo/espacios/${id}`, data)
      : this.http.post<ParkingSpace>('/api/parqueo/espacios', data);
  }
  enter(request: EntryRequest) {
    return this.http.post<ParkingSpace>('/api/parqueo/estancias', request);
  }
  exit(idEstancia: number, observaciones: string | null) {
    return this.http.post<void>(`/api/parqueo/estancias/${idEstancia}/salida`, { observaciones });
  }
  move(idEstancia: number, idEspacio: number) {
    return this.http.put<ParkingSpace>(`/api/parqueo/estancias/${idEstancia}/espacio`, { idEspacio });
  }
  history(filter: { placa?: string; desde?: string; hasta?: string; pagina: number; tamano: number }) {
    return this.http.get<Page<ParkingStay>>('/api/parqueo/historial', { params: queryParams(filter) });
  }
  reportIncident(request: IncidentRequest) {
    return this.http.post<{ idIncidente: number }>('/api/parqueo/incidentes', request);
  }
  incidents(pagina = 1, tamano = 20) {
    return this.http.get<Page<ParkingIncident>>('/api/parqueo/incidentes', { params: queryParams({ pagina, tamano }) });
  }
  reservations(texto: string) {
    return this.http.get<ParkingReservation[]>('/api/parqueo/reservas', { params: queryParams({ texto }) });
  }
}
