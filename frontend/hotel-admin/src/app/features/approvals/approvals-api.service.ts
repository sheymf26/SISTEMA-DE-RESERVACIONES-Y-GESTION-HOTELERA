import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface ApprovalPanel {
  pendientes: number;
  aprobadas: number;
  rechazadas: number;
  canceladas: number;
  resueltasHoy: number;
}
export interface ApprovalRequest {
  idSolicitud: number;
  codigoSolicitud: string;
  tipo: string;
  entidad: string;
  idEntidad: number | null;
  referencia: string | null;
  resumen: string;
  motivo: string;
  estado: string;
  solicitadoPor: number;
  solicitante: string;
  fechaSolicitud: string;
  resueltoPor: number | null;
  resolutor: string | null;
  fechaResolucion: string | null;
  motivoResolucion: string | null;
  fechaEjecucion: string | null;
  resultadoEjecucion: string | null;
  operacion: Record<string, unknown> | null;
}
export interface ApprovalFilter {
  estado?: string | null;
  tipo?: string | null;
  desde?: string | null;
  hasta?: string | null;
  pagina: number;
  tamano: number;
}

export const APPROVAL_TYPES: Record<string, string> = {
  DESCUENTO_EXTRAORDINARIO: 'Descuento extraordinario',
  CAMBIO_SALARIO: 'Cambio de salario',
  CAMBIO_TARIFA_HABITACION: 'Cambio de tarifa',
  CAMBIO_PRECIO_PRODUCTO: 'Cambio de precio',
  DEVOLUCION_EXCEPCIONAL: 'Devolución excepcional',
  CANCELACION_EXCEPCIONAL: 'Cancelación excepcional',
  CAMBIO_PARAMETRO: 'Cambio de parámetro',
  OTRA: 'Otra excepción',
};

@Injectable({ providedIn: 'root' })
export class ApprovalsApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<ApprovalPanel>('/api/aprobaciones/panel');
  }
  list(filter: ApprovalFilter, mine = false) {
    return this.http.get<Page<ApprovalRequest>>(mine ? '/api/aprobaciones/mias' : '/api/aprobaciones/solicitudes', {
      params: queryParams({ ...filter }),
    });
  }
  get(id: number) {
    return this.http.get<ApprovalRequest>(`/api/aprobaciones/solicitudes/${id}`);
  }
  approve(id: number, motivo: string) {
    return this.http.post<ApprovalRequest>(`/api/aprobaciones/solicitudes/${id}/aprobacion`, { motivo });
  }
  reject(id: number, motivo: string) {
    return this.http.post<ApprovalRequest>(`/api/aprobaciones/solicitudes/${id}/rechazo`, { motivo });
  }
  withdraw(id: number, motivo: string | null) {
    return this.http.post<ApprovalRequest>(`/api/aprobaciones/solicitudes/${id}/cancelacion`, { motivo });
  }
  exception(resumen: string, motivo: string) {
    return this.http.post<ApprovalRequest>('/api/aprobaciones/excepciones', { resumen, motivo });
  }
}
