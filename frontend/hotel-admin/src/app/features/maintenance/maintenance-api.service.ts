import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface MaintenancePanel {
  pendientes: number;
  enProceso: number;
  finalizadas30Dias: number;
  urgentes: number;
  habitacionesFueraServicio: number;
  habitacionesEnMantenimiento: number;
}
export interface MaintenanceRequest {
  idSolicitud: number;
  codigoSolicitud: string;
  idHabitacion: number | null;
  habitacion: string | null;
  ubicacion: string;
  descripcion: string;
  prioridad: string;
  estado: string;
  fueraDeServicio: boolean;
  estadoHabitacion: string | null;
  idTecnico: number | null;
  tecnico: string | null;
  reportadoPor: string;
  fechaReporte: string;
  fechaInicio: string | null;
  fechaFin: string | null;
  idSolicitudOrigen: number | null;
  resultadoFinal: string | null;
  codigoSolicitudOrigen: string | null;
}
export interface MaintenanceDetail {
  solicitud: MaintenanceRequest;
  observaciones: { idNota: number; texto: string; fecha: string; usuario: string }[];
}
export interface Technician {
  idEmpleado: number;
  nombre: string;
  solicitudesAbiertas: number;
}
export interface ReportRequest {
  descripcion: string;
  idHabitacion: number | null;
  ubicacion: string | null;
  prioridad: string;
  fueraDeServicio: boolean;
  idTecnico: number | null;
}

export const PRIORITIES = ['BAJA', 'MEDIA', 'ALTA', 'URGENTE'];

@Injectable({ providedIn: 'root' })
export class MaintenanceApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<MaintenancePanel>('/api/mantenimiento/panel');
  }
  list(filter: { estado?: string | null; prioridad?: string | null; soloAsignadasAMi?: boolean; pagina: number; tamano: number }) {
    return this.http.get<Page<MaintenanceRequest>>('/api/mantenimiento/solicitudes', {
      params: queryParams({ ...filter, soloAsignadasAMi: filter.soloAsignadasAMi || null }),
    });
  }
  get(id: number) {
    return this.http.get<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}`);
  }
  // Con origen: problema adicional encontrado al atender otra solicitud
  report(request: ReportRequest, origen: number | null = null) {
    return origen
      ? this.http.post<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${origen}/adicional`, request)
      : this.http.post<MaintenanceDetail>('/api/mantenimiento/solicitudes', request);
  }
  assign(id: number, idTecnico: number) {
    return this.http.put<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}/tecnico`, { idTecnico });
  }
  start(id: number) {
    return this.http.post<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}/inicio`, {});
  }
  note(id: number, texto: string) {
    return this.http.post<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}/observaciones`, { texto });
  }
  finish(id: number, texto: string) {
    return this.http.post<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}/fin`, { texto });
  }
  cancel(id: number, texto: string) {
    return this.http.post<MaintenanceDetail>(`/api/mantenimiento/solicitudes/${id}/cancelacion`, { texto });
  }
  authorize(idHabitacion: number) {
    return this.http.post<void>(`/api/mantenimiento/habitaciones/${idHabitacion}/autorizacion`, {});
  }
  technicians() {
    return this.http.get<Technician[]>('/api/mantenimiento/tecnicos');
  }
}
