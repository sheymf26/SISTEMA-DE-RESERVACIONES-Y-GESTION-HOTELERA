import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { FiscalProfile, InvoiceMode } from './fiscal-api.service';

export interface InvoiceFilters {
  tipoDocumento: '' | 'FE' | 'TE' | 'NC';
  estado: '' | 'EMITIDA' | 'PAGADA' | 'ANULADA';
  estadoHacienda: '' | 'PENDIENTE' | 'ENVIADA' | 'ACEPTADA' | 'RECHAZADA';
  desde: string;
  hasta: string;
  texto: string;
}
export const EMPTY_INVOICE_FILTERS: InvoiceFilters = {
  tipoDocumento: '',
  estado: '',
  estadoHacienda: '',
  desde: '',
  hasta: '',
  texto: '',
};
export const DOCUMENT_LABELS: Record<string, string> = {
  FE: 'Factura electrónica',
  TE: 'Tiquete electrónico',
  NC: 'Nota de crédito',
};

export interface InvoiceSummary {
  modalidad?: InvoiceMode;
  identificadorPublico?: string;
  idFactura: number;
  numeroFactura: string;
  tipoDocumento: string;
  consecutivo: string;
  clave: string;
  tipoFactura: string;
  idReserva: number;
  codigoReserva: string;
  idCliente: number;
  receptorNombre: string;
  receptorIdentificacion: string;
  fechaEmision: string;
  total: number;
  estado: string;
  estadoHacienda: string;
}
export interface InvoicePage {
  total: number;
  pagina: number;
  tamano: number;
  items: InvoiceSummary[];
}
export interface InvoiceRef {
  idFactura: number;
  numeroFactura: string;
  tipoDocumento: string;
  consecutivo: string;
}
export interface InvoiceLine {
  numeroLinea: number;
  tipoLinea: string;
  codigoCabys: string | null;
  descripcion: string;
  cantidad: number;
  unidadMedida: string;
  precioUnitario: number;
  montoTotal: number;
  porcentajeDescuento: number;
  montoDescuento: number;
  naturalezaDescuento: string | null;
  subTotal: number;
  porcentajeImpuesto: number;
  montoImpuesto: number;
  totalLinea: number;
}
export interface Invoice extends InvoiceSummary {
  datosComprobante?: {
    modalidad: InvoiceMode; identificadorPublico: string; perfilFiscal: FiscalProfile | null;
    emisor: { nombreHotel: string | null; identificacion: string | null; telefono: string | null; correo: string | null; direccion: string | null } | null;
    pagos: { tipoMovimiento: string; metodo: string; monto: number; fecha: string }[]; fechaEmisionUtc: string | null;
  } | null;
  codigoActividad: string;
  condicionVenta: string;
  medioPago: string | null;
  moneda: string;
  receptorTipoId: string;
  receptorCorreo: string;
  subtotal: number;
  descuento: number;
  impuesto: number;
  referencia: InvoiceRef | null;
  razonReferencia: string | null;
  notaCredito: InvoiceRef | null;
  motivoAnulacion: string | null;
  fechaAnulacion: string | null;
  mensajeHacienda: string | null;
  fechaEnvioHacienda: string | null;
  fechaRespuestaHacienda: string | null;
  tieneXml: boolean;
  lineas: InvoiceLine[];
}

@Injectable({ providedIn: 'root' })
export class BillingApiService {
  private readonly http = inject(HttpClient);
  private readonly url = '/api/facturas';

  list(filters: InvoiceFilters, page: number, size: number) {
    return this.http.get<InvoicePage>(this.url, {
      params: queryParams({ ...filters, pagina: page, tamano: size }),
    });
  }
  get(id: number) {
    return this.http.get<Invoice>(`${this.url}/${id}`);
  }
  xml(id: number, response: boolean) {
    return this.http.get(`${this.url}/${id}/xml`, {
      params: queryParams({ respuesta: response || null }),
      responseType: 'blob',
    });
  }
  rebill(idReserva: number) {
    return this.http.post<Invoice>(`${this.url}/estadia`, { idReserva });
  }
  void(id: number, motivo: string) {
    return this.http.post<{ idNotaCredito: number; consecutivo: string; total: number }>(
      `${this.url}/${id}/anulacion`,
      { motivo },
    );
  }
  sendToHacienda(id: number) {
    return this.http.post<{ estadoHacienda: string; mensaje: string }>(
      `${this.url}/${id}/hacienda`,
      {},
    );
  }
}
