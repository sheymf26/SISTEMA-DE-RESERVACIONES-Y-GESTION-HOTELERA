import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { ReservationDetail } from '../reservations/models/reservation-api';
import type { OperationalState } from './operational-status.component';

export interface StayRoom {
  idReservaHabitacion: number;
  idHabitacion: number;
  codigo: string;
  estadoHabitacion: string;
  adultos: number;
  ninos: number;
}
export interface Stay {
  operacion?: OperationalState | null;
  idReserva: number;
  codigoReserva: string;
  estado: string;
  idCliente: number;
  cliente: string;
  telefono: string | null;
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: StayRoom[];
  total: number;
  montoPagado: number;
  saldoTotal: number;
}
export interface ReceptionPanel {
  consultaUtc?: string;
  fecha: string;
  llegadas: Stay[];
  salidas: Stay[];
  hospedados: Stay[];
}
export interface CheckOutResult {
  idFactura: number;
  tipoDocumento: string;
  consecutivo: string;
  clave: string;
  subtotal: number;
  descuento: number;
  impuesto: number;
  total: number;
  estado: string;
  montoPagado: number;
  saldoPorCobrar: number;
  saldoAFavorCliente: number;
}
export interface RoomCard {
  idTarjeta: number;
  idReservaHabitacion: number;
  habitacion: string;
  codigoTarjeta: string;
  estado: string;
  validaDesde: string;
  validaHasta: string;
  fechaEmision: string;
  fechaRevocacion: string | null;
}
export interface IssuedCard {
  idTarjeta: number;
  codigoTarjeta: string;
  tokenQR: string;
  validaHasta: string;
}

@Injectable({ providedIn: 'root' })
export class ReceptionApiService {
  private readonly http = inject(HttpClient);
  private readonly url = '/api/recepcion';

  panel(fecha?: string) {
    return this.http.get<ReceptionPanel>(`${this.url}/panel`, {
      params: queryParams({ fecha }),
    });
  }
  checkIn(id: number) {
    return this.http.post<ReservationDetail>(`${this.url}/reservas/${id}/checkin`, {});
  }
  noShow(id: number, motivo: string, montoPagadoEsperado: number, porcentajeEsperado: number) {
    return this.http.post<ReservationDetail>(`${this.url}/reservas/${id}/no-show`, { motivo, montoPagadoEsperado, porcentajeEsperado });
  }
  checkOut(id: number) {
    return this.http.post<CheckOutResult>(`${this.url}/reservas/${id}/checkout`, {});
  }
  cards(id: number) {
    return this.http.get<RoomCard[]>(`${this.url}/reservas/${id}/tarjetas`);
  }
  issueCard(id: number, line: number) {
    return this.http.post<IssuedCard>(
      `${this.url}/reservas/${id}/lineas/${line}/tarjetas`,
      {},
    );
  }
  revokeCard(card: number) {
    return this.http.post<void>(`${this.url}/tarjetas/${card}/revocacion`, {});
  }
}
