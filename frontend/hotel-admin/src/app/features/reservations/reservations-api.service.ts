import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import {
  AvailableType,
  CancellationQuote,
  CancellationRefund,
  Client,
  Discount,
  GuestData,
  NewClient,
  PaymentMethod,
  PaymentType,
  ReservationDetail,
  ReservationFilters,
  ReservationPage,
  ReservationRequest,
} from './models/reservation-api';

export const RESERVATIONS_PAGE_SIZE = 15;

@Injectable({ providedIn: 'root' })
export class ReservationsApiService {
  private readonly http = inject(HttpClient);
  private readonly url = '/api/reservas';

  list(
    filters: ReservationFilters & { idCliente?: number },
    page: number,
    size = RESERVATIONS_PAGE_SIZE,
  ) {
    let params = new HttpParams().set('pagina', page).set('tamano', size);
    for (const [key, value] of Object.entries(filters)) {
      if (value) params = params.set(key, String(value).trim());
    }
    return this.http.get<ReservationPage>(this.url, { params });
  }
  get(id: number) {
    return this.http.get<ReservationDetail>(`${this.url}/${id}`);
  }
  create(request: ReservationRequest) {
    return this.http.post<ReservationDetail>(this.url, request);
  }
  availability(entry: string, exit: string, people: number) {
    const params = new HttpParams()
      .set('fechaEntrada', entry)
      .set('fechaSalida', exit)
      .set('personas', people);
    return this.http.get<AvailableType[]>('/api/disponibilidad', { params });
  }
  discount(id: number, value: { idDescuento: number | null; codigo: string | null }) {
    return this.http.post<ReservationDetail>(`${this.url}/${id}/descuento`, value);
  }
  discounts() {
    return this.http.get<Discount[]>('/api/descuentos');
  }
  pay(
    id: number,
    value: { tipoMovimiento: PaymentType; metodo: PaymentMethod; monto: number; referencia: string | null },
  ) {
    return this.http.post<ReservationDetail>(`${this.url}/${id}/pagos`, value);
  }
  voidPayment(id: number, payment: number, motivo: string) {
    return this.http.post<ReservationDetail>(
      `${this.url}/${id}/pagos/${payment}/anulacion`,
      { motivo },
    );
  }
  occupancy(id: number, line: number, adultos: number, ninos: number) {
    return this.http.put<ReservationDetail>(
      `${this.url}/${id}/lineas/${line}/ocupacion`,
      { adultos, ninos },
    );
  }
  changeRoom(id: number, line: number, motivo: string, idHabitacionNueva: number | null) {
    return this.http.post<ReservationDetail>(
      `${this.url}/${id}/lineas/${line}/cambio`,
      { motivo, idHabitacionNueva },
    );
  }
  addGuest(id: number, line: number, guest: GuestData) {
    return this.http.post<{ idHuesped: number }>(
      `${this.url}/${id}/lineas/${line}/huespedes`,
      guest,
    );
  }
  updateGuest(id: number, line: number, guest: number, value: GuestData) {
    return this.http.put<void>(
      `${this.url}/${id}/lineas/${line}/huespedes/${guest}`,
      value,
    );
  }
  cancellationQuote(id: number) {
    return this.http.get<CancellationQuote>(`${this.url}/${id}/cancelacion`);
  }
  cancel(id: number, motivo: string, metodoReembolso: PaymentMethod) {
    return this.http.post<CancellationQuote>(`${this.url}/${id}/cancelacion`, {
      motivo,
      metodoReembolso,
    });
  }
  processCancellationRefund(id: number, value: { monto: number | null; motivo: string; estado: string }) {
    return this.http.post<CancellationRefund>(`${this.url}/${id}/devolucion-cancelacion`, value);
  }
  // Excepciones que pasan por el Jefe General: 202 queda PENDIENTE, 200 ya aplicada (la registró el Jefe)
  exceptionalDiscount(id: number, value: { tipo: string; valor: number; aplicaA: string; motivo: string }) {
    return this.http.post<ExceptionResult>(`${this.url}/${id}/descuento-extraordinario`, value);
  }
  exceptionalCancel(id: number, value: { porcentajePenalizacion: number; motivo: string }) {
    return this.http.post<ExceptionResult>(`${this.url}/${id}/cancelacion-excepcional`, value);
  }
  exceptionalRefund(id: number, value: { monto: number; metodo: string; motivo: string }) {
    return this.http.post<ExceptionResult>(`${this.url}/${id}/devolucion-excepcional`, value);
  }
  searchClients(text: string) {
    return this.http.get<Client[]>('/api/clientes', {
      params: new HttpParams().set('texto', text.trim()),
    });
  }
  registerClient(client: NewClient) {
    return this.http.post<{ idCliente: number }>('/api/clientes', client);
  }
  client(id: number) {
    return this.http.get<Client>(`/api/clientes/${id}`);
  }
  updateContact(
    id: number,
    value: { nombre: string; apellidos: string; correo: string; telefono: string | null },
  ) {
    return this.http.put<void>(`/api/clientes/${id}/contacto`, value);
  }
}

export interface ExceptionResult {
  idSolicitud: number;
  codigoSolicitud: string;
  estado: string;
  resultadoEjecucion: string | null;
}
