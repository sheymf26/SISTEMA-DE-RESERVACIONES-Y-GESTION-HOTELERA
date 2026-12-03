import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';

export type RoomState = 'DISPONIBLE' | 'OCUPADA' | 'LIMPIEZA' | 'MANTENIMIENTO' | 'FUERA_SERVICIO';
export const ROOM_STATE_LABELS: Record<RoomState, string> = {
  DISPONIBLE: 'Disponible',
  OCUPADA: 'Ocupada',
  LIMPIEZA: 'En limpieza',
  MANTENIMIENTO: 'Mantenimiento',
  FUERA_SERVICIO: 'Fuera de servicio',
};
// OCUPADA solo la pone el check-in
export const SETTABLE_STATES: RoomState[] = ['DISPONIBLE', 'LIMPIEZA', 'MANTENIMIENTO', 'FUERA_SERVICIO'];

export interface Building {
  idEdificio: number;
  numero: number;
  codigo: string;
  nombre: string;
  pisos: { idPiso: number; numero: number; habitacionesActivas: number }[];
}
export interface BuildingOccupancy {
  edificio: string;
  totalHabitaciones: number;
  ocupadas: number;
  enLimpieza: number;
  fueraDeServicio: number;
  reservadasHoy: number;
  porcentajeOcupacion: number;
}
export interface RoomSummary {
  idHabitacion: number;
  codigo: string;
  edificio: string;
  piso: number;
  numeroEnPiso: number;
  idTipoHabitacion: number;
  tipoHabitacion: string;
  estado: RoomState;
  activa: boolean;
}
export interface RoomBlock {
  idBloqueo: number;
  fechaDesde: string;
  fechaHasta: string;
  motivo: string;
  activo: boolean;
  creadoPor: string | null;
  fechaCreacion: string;
}

@Injectable({ providedIn: 'root' })
export class FacilitiesApiService {
  private readonly http = inject(HttpClient);

  buildings() {
    return this.http.get<Building[]>('/api/edificios');
  }
  occupancy() {
    return this.http.get<BuildingOccupancy[]>('/api/habitaciones/ocupacion');
  }
  rooms(estado: RoomState | null = null) {
    return this.http.get<RoomSummary[]>('/api/habitaciones', {
      params: queryParams({ estado, activa: true }),
    });
  }
  setState(id: number, estado: RoomState) {
    return this.http.put<void>(`/api/habitaciones/${id}/estado`, { estado });
  }
  blocks(id: number, all = false) {
    return this.http.get<RoomBlock[]>(`/api/habitaciones/${id}/bloqueos`, {
      params: queryParams({ todos: all || null }),
    });
  }
  createBlock(id: number, value: { fechaDesde: string; fechaHasta: string; motivo: string }) {
    return this.http.post<unknown>(`/api/habitaciones/${id}/bloqueos`, value);
  }
  cancelBlock(id: number, block: number) {
    return this.http.delete<void>(`/api/habitaciones/${id}/bloqueos/${block}`);
  }
}
