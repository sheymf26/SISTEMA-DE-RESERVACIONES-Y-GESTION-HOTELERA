import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface CleaningPanel {
  pendientes: number;
  enLimpieza: number;
  limpiasHoy: number;
  requierenMantenimiento: number;
}
// EstadoLimpieza: PENDIENTE, EN_LIMPIEZA, LIMPIA o MANTENIMIENTO
export interface CleaningRoom {
  idHabitacion: number;
  habitacion: string;
  piso: number;
  idEdificio: number;
  edificio: string;
  estadoHabitacion: string;
  estadoLimpieza: string;
  idLimpieza: number | null;
  idEmpleado: number | null;
  empleado: string | null;
  fechaInicio: string | null;
  fechaFin: string | null;
  solicitudesAbiertas: number;
}
export interface CleaningRecord {
  idLimpieza: number;
  estado: string;
  fechaInicio: string;
  fechaFin: string | null;
  observaciones: string | null;
  empleado: string;
  finalizadaPor: string | null;
}

@Injectable({ providedIn: 'root' })
export class HousekeepingApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<CleaningPanel>('/api/limpieza/panel');
  }
  rooms(estado: string | null, idEdificio: number | null) {
    return this.http.get<Page<CleaningRoom>>('/api/limpieza/habitaciones', {
      params: queryParams({ estado, idEdificio, tamano: 100 }),
    });
  }
  start(idHabitacion: number) {
    return this.http.post<void>(`/api/limpieza/habitaciones/${idHabitacion}/inicio`, {});
  }
  finish(idHabitacion: number, observaciones: string | null) {
    return this.http.post<{ idHabitacion: number; codigo: string; estado: string }>(
      `/api/limpieza/habitaciones/${idHabitacion}/fin`,
      { observaciones },
    );
  }
  history(idHabitacion: number) {
    return this.http.get<CleaningRecord[]>(`/api/limpieza/habitaciones/${idHabitacion}/historial`);
  }
}
