import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';

export interface DaySummary {
  fecha: string;
  habitaciones: number;
  ocupadas: number;
  enLimpieza: number;
  llegadasPendientes: number;
  salidasPendientes: number;
  reservasSinAnticipo: number;
  pedidosEnCurso: number;
  facturadoMes: number;
  comprobantesSinRespuesta: number;
  comprobantesRechazados: number;
}
export interface IncomeRow {
  periodo: string;
  comprobantes: number;
  notasCredito: number;
  hospedaje: number;
  servicioHabitacion: number;
  penalizaciones: number;
  descuentos: number;
  impuestos: number;
  total: number;
}
export interface OccupancyRow {
  fecha: string;
  habitaciones: number;
  ocupadas: number;
  porcentajeOcupacion: number;
  ingresoHospedaje: number;
  tarifaPromedio: number;
  ingresoPorHabitacion: number;
}
export interface FrequentClientRow {
  idCliente: number;
  cliente: string;
  correo: string;
  esFrecuente: boolean;
  estadiasCompletadas: number;
  estadias: number;
  noches: number;
  totalReservado: number;
  ultimaSalida: string;
}
export interface ProductRow {
  idProducto: number;
  producto: string;
  categoria: string;
  cantidad: number;
  ingreso: number;
  pedidos: number;
}
export interface ReportRange {
  desde: string;
  hasta: string;
  agrupacion: 'DIA' | 'MES';
  top: number;
}

@Injectable({ providedIn: 'root' })
export class ReportsApiService {
  private readonly http = inject(HttpClient);
  private readonly url = '/api/reportes';

  summary() {
    return this.http.get<DaySummary>(`${this.url}/resumen`);
  }
  income(range: ReportRange) {
    return this.http.get<IncomeRow[]>(`${this.url}/ingresos`, { params: queryParams({ ...range }) });
  }
  occupancy(range: ReportRange) {
    return this.http.get<OccupancyRow[]>(`${this.url}/ocupacion`, { params: queryParams({ ...range }) });
  }
  frequentClients(range: ReportRange) {
    return this.http.get<FrequentClientRow[]>(`${this.url}/clientes-frecuentes`, { params: queryParams({ ...range }) });
  }
  topProducts(range: ReportRange) {
    return this.http.get<ProductRow[]>(`${this.url}/productos-mas-vendidos`, { params: queryParams({ ...range }) });
  }
}
