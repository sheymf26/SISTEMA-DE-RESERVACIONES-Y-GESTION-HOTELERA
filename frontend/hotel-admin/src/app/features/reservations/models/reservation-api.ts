// Contratos de /api/reservas, /api/disponibilidad y /api/clientes (camelCase de ASP.NET)
import type { OperationalState } from '../../reception/operational-status.component';

export type ReservationStatus =
  | 'PENDIENTE'
  | 'CONFIRMADA'
  | 'CHECKIN'
  | 'CHECKOUT'
  | 'CANCELADA'
  | 'EXPIRADA'
  | 'NO_SHOW';

export const RESERVATION_STATUS_LABELS: Record<ReservationStatus, string> = {
  PENDIENTE: 'Pendiente de anticipo',
  CONFIRMADA: 'Confirmada',
  CHECKIN: 'Hospedado',
  CHECKOUT: 'Finalizada',
  CANCELADA: 'Cancelada',
  EXPIRADA: 'Expirada',
  NO_SHOW: 'No se presentó',
};

export const RESERVATION_STATUSES = Object.keys(
  RESERVATION_STATUS_LABELS,
) as ReservationStatus[];

export type PaymentMethod = 'EFECTIVO' | 'TARJETA' | 'TRANSFERENCIA' | 'SINPE';
export type PaymentType = 'ANTICIPO' | 'ABONO' | 'PAGO_FINAL' | 'REEMBOLSO';
export const PAYMENT_METHODS: PaymentMethod[] = [
  'EFECTIVO',
  'TARJETA',
  'TRANSFERENCIA',
  'SINPE',
];
export const PAYMENT_TYPE_LABELS: Record<PaymentType, string> = {
  ANTICIPO: 'Anticipo',
  ABONO: 'Abono',
  PAGO_FINAL: 'Pago final',
  REEMBOLSO: 'Reembolso',
};

export type IdType = 'CEDULA' | 'DIMEX' | 'PASAPORTE';
export const ID_TYPES: IdType[] = ['CEDULA', 'DIMEX', 'PASAPORTE'];

export interface ReservationSummary {
  operacion?: OperationalState | null;
  idReserva: number;
  codigoReserva: string;
  estado: ReservationStatus;
  canal: string;
  idCliente: number;
  cliente: string;
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: string[];
  total: number;
  montoPagado: number;
  saldoTotal: number;
  fechaExpiracion: string | null;
  fechaCreacion: string;
}
export interface ReservationPage {
  total: number;
  pagina: number;
  tamano: number;
  items: ReservationSummary[];
}
export interface ReservationFilters {
  estado: ReservationStatus | '';
  desde: string;
  hasta: string;
  texto: string;
}
export const EMPTY_RESERVATION_FILTERS: ReservationFilters = {
  estado: '',
  desde: '',
  hasta: '',
  texto: '',
};

export interface Guest {
  idHuesped: number;
  nombreCompleto: string;
  tipoIdentificacion: IdType | null;
  identificacion: string | null;
  esMenor: boolean;
}
export interface ReservationLine {
  idReservaHabitacion: number;
  idHabitacion: number;
  habitacion: string;
  tipoHabitacion: string;
  fechaDesde: string;
  fechaHasta: string;
  adultos: number;
  ninos: number;
  personasExtra: number;
  noches: number;
  precioNoche: number;
  montoTotal: number;
  estado: string;
  motivoCambio: string | null;
  huespedes: Guest[];
}
export interface Installment {
  numero: number;
  concepto: string;
  montoProgramado: number;
  montoPagado: number;
  saldoPendiente: number;
  fechaLimite: string;
  estado: string;
  fechaPago: string | null;
}
export interface Payment {
  idPago: number;
  tipoMovimiento: PaymentType;
  metodo: PaymentMethod;
  monto: number;
  referencia: string | null;
  anulado: boolean;
  fecha: string;
  motivoAnulacion: string | null;
  fechaAnulacion: string | null;
}
export interface ReservationDetail {
  operacion?: OperationalState | null;
  preferenciaFacturacion?: { modalidad: 'NORMAL' | 'ELECTRONICA_SIMULADA'; idPerfilFiscal: number | null } | null;
  devolucionCancelacion?: CancellationRefund | null;
  condicionesPolitica?: { version: number; codigo: string; descripcion: string; fechaAceptacionUtc: string | null; evidencia: string | null } | null;
  idReserva: number;
  codigoReserva: string;
  estado: ReservationStatus;
  canal: string;
  cliente: {
    idCliente: number;
    nombreCompleto: string;
    tipoIdentificacion: string;
    identificacion: string;
    correo: string;
    telefono: string | null;
    esFrecuente: boolean;
  };
  fechaEntrada: string;
  fechaSalida: string;
  noches: number;
  descuento: string | null;
  subtotal: number;
  montoDescuento: number;
  montoImpuesto: number;
  total: number;
  porcentajeAnticipo: number;
  anticipoRequerido: number;
  montoPagado: number;
  saldoAnticipo: number;
  saldoTotal: number;
  fechaExpiracion: string | null;
  observaciones: string | null;
  fechaCreacion: string;
  habitaciones: ReservationLine[];
  planAbonos: Installment[];
  pagos: Payment[];
  cancelacion: {
    fechaCancelacion: string;
    horasAntelacion: number;
    porcentajeAplicado: number;
    eraClienteFrecuente: boolean;
    montoPagado: number;
    montoRetenido: number;
    montoReembolso: number;
    motivo: string;
  } | null;
}

export interface CancellationQuote {
  versionPolitica: number;
  totalReserva: number;
  totalRecibido: number;
  devolucionesAnteriores: number;
  maximoReembolsable: number;
  estadoDevolucion?: string;
  horasAntelacion: number;
  politica: string | null;
  porcentajePenalizacion: number;
  esFrecuente: boolean;
  porcentajeAplicado: number;
  montoPagado: number;
  montoRetenido: number;
  montoReembolso: number;
}

export interface CancellationRefund {
  idDevolucion: number; estado: 'PENDIENTE' | 'PROCESADA' | 'RECHAZADA' | 'FALLIDA';
  maximoReembolsable: number; montoProcesado: number | null; metodo: PaymentMethod;
  motivo: string | null; fechaRegistroUtc: string; fechaProcesoUtc: string | null; naturaleza: string;
}

export interface AvailableRoom {
  idHabitacion: number;
  codigo: string;
  edificio: string;
  piso: number;
  amenidades: { codigo: string; nombre: string; esExtra: boolean }[];
}
export interface AvailableType {
  idTipoHabitacion: number;
  tipo: string;
  descripcion: string | null;
  capacidadBase: number;
  capacidadMaxima: number;
  cantidadCamas: number;
  tipoCama: string;
  metrosCuadrados: number | null;
  precioBaseNoche: number;
  precioBasePersonaExtra: number;
  subtotalEstimado: number;
  disponibles: number;
  habitaciones: AvailableRoom[];
}

export interface RequestedRoom {
  idHabitacion: number | null;
  idTipoHabitacion: number | null;
  adultos: number;
  ninos: number;
}
export interface ReservationRequest {
  facturacion: { modalidad: 'NORMAL' | 'ELECTRONICA_SIMULADA'; idPerfilFiscal: number | null };
  versionPoliticaAceptada: number;
  aceptaPolitica: boolean;
  fechaEntrada: string;
  fechaSalida: string;
  habitaciones: RequestedRoom[];
  idCliente: number;
  codigoDescuento?: string | null;
  observaciones?: string | null;
}

export interface Client {
  idCliente: number;
  tipoIdentificacion: IdType;
  identificacion: string;
  nombre: string;
  apellidos: string;
  correo: string;
  telefono: string | null;
  esFrecuente: boolean;
  estadiasCompletadas: number;
  activo: boolean;
  fechaRegistro: string;
  reservasVigentes: number;
}
export interface NewClient {
  tipoIdentificacion: IdType;
  identificacion: string;
  nombre: string;
  apellidos: string;
  correo: string;
  telefono: string | null;
}

export interface Discount {
  idDescuento: number;
  codigo: string | null;
  nombre: string;
  clase: string;
  tipo: 'PORCENTAJE' | 'MONTO';
  valor: number;
  activo: boolean;
}

export interface GuestData {
  nombreCompleto: string;
  tipoIdentificacion: IdType | null;
  identificacion: string | null;
  esMenor: boolean;
}

// Fecha local en formato yyyy-MM-dd (DateOnly de la API)
export function isoDate(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}
export function addDays(value: string, days: number): string {
  const [y, m, d] = value.split('-').map(Number);
  return isoDate(new Date(y, m - 1, d + days));
}
