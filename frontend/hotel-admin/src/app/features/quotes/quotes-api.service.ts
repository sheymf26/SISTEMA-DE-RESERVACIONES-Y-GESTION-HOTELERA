import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface QuotePanel {
  creadas: number;
  pendientes: number;
  aceptadas: number;
  vencidas: number;
  rechazadas: number;
  creadasEsteMes: number;
}
// estadoVigente incluye VENCIDA (una PENDIENTE cuya vigencia ya pasó)
export interface QuoteSummary {
  idCotizacion: number;
  codigoCotizacion: string;
  idCliente: number | null;
  nombreCliente: string;
  telefono: string | null;
  correo: string | null;
  fechaCreacion: string;
  fechaEntrada: string;
  fechaSalida: string;
  total: number;
  anticipo: number;
  estado: string;
  estadoVigente: string;
  fechaVencimiento: string;
  idReserva: number | null;
  codigoReserva: string | null;
  creadoPor: string;
}
export interface QuoteTotals {
  idCotizacion: number;
  codigoCotizacion: string | null;
  idCliente: number | null;
  nombreCliente: string | null;
  telefono: string | null;
  correo: string | null;
  fechaEntrada: string | null;
  fechaSalida: string | null;
  noches: number;
  adultos: number;
  ninos: number;
  habitaciones: number;
  subtotal: number;
  descuento: string | null;
  montoDescuento: number;
  subtotalServicios: number;
  cargoServicio: number;
  montoImpuesto: number;
  total: number;
  porcentajeAnticipo: number;
  anticipo: number;
  estado: string | null;
  estadoVigente: string | null;
  fechaVencimiento: string;
  idReserva: number | null;
  codigoReserva: string | null;
  observaciones: string | null;
  motivoRechazo: string | null;
  creadoPor: string | null;
  fechaCreacion: string | null;
  fechaModificacion: string | null;
}
export interface QuoteRoomLine {
  idTipoHabitacion: number;
  tipoHabitacion: string;
  cantidad: number;
  adultos: number;
  ninos: number;
  noches: number;
  precioNochePromedio: number;
  subtotal: number;
  disponiblesAhora: number;
}
export interface QuoteServiceLine {
  idProducto: number;
  producto: string;
  cantidad: number;
  precioUnitario: number;
  subtotal: number;
}
export interface QuoteDetail {
  cotizacion: QuoteTotals;
  habitaciones: QuoteRoomLine[];
  servicios: QuoteServiceLine[];
}
export interface QuoteData {
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: { idTipoHabitacion: number; cantidad: number; adultos: number; ninos: number }[];
  idCliente: number | null;
  nombreCliente: string | null;
  telefono: string | null;
  correo: string | null;
  servicios: { idProducto: number; cantidad: number }[] | null;
  codigoDescuento: string | null;
  observaciones: string | null;
}

@Injectable({ providedIn: 'root' })
export class QuotesApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<QuotePanel>('/api/cotizaciones/panel');
  }
  list(filter: { estado?: string | null; texto?: string | null; pagina: number; tamano: number }) {
    return this.http.get<Page<QuoteSummary>>('/api/cotizaciones', { params: queryParams({ ...filter }) });
  }
  get(id: number) {
    return this.http.get<QuoteDetail>(`/api/cotizaciones/${id}`);
  }
  calculate(data: QuoteData) {
    return this.http.post<QuoteDetail>('/api/cotizaciones/calculo', data);
  }
  save(id: number | null, data: QuoteData) {
    return id
      ? this.http.put<QuoteDetail>(`/api/cotizaciones/${id}`, data)
      : this.http.post<QuoteDetail>('/api/cotizaciones', data);
  }
  reject(id: number, motivo: string) {
    return this.http.post<QuoteDetail>(`/api/cotizaciones/${id}/rechazo`, { motivo });
  }
  // Devuelve la reservación PENDIENTE: se confirma al pagar el anticipo
  convert(id: number, idCliente: number | null, policy: { version: number; acepta: boolean }, facturacion: { modalidad: string; idPerfilFiscal: number | null }) {
    return this.http.post<{ idReserva: number; codigoReserva: string }>(`/api/cotizaciones/${id}/conversion`, {
      idCliente,
      canal: 'RECEPCION',
      versionPoliticaAceptada: policy.version,
      aceptaPolitica: policy.acepta,
      facturacion,
    });
  }
}
