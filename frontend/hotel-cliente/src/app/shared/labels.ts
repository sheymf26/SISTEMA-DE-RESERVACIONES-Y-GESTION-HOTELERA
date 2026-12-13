import { t } from '../core/i18n/idioma';

// Textos y estilos de los estados que devuelve la API (el texto se traduce al mostrarlo)

const RESERVA: Record<string, [string, string]> = {
  PENDIENTE: ['Pendiente de pago', 'alerta'],
  CONFIRMADA: ['Confirmada', ''],
  CHECKIN: ['Hospedado', ''],
  CHECKOUT: ['Finalizada', 'neutro'],
  CANCELADA: ['Cancelada', 'error'],
  EXPIRADA: ['Expirada', 'neutro'],
  NO_SHOW: ['No se presentó', 'error'],
};

const PEDIDO: Record<string, [string, string]> = {
  PENDIENTE: ['Recibido', 'alerta'],
  CONFIRMADO: ['Aceptado por cocina', ''],
  EN_PREPARACION: ['En preparación', ''],
  EMPAQUETADO: ['Listo para salir', ''],
  EN_CAMINO: ['En camino', ''],
  ENTREGADO: ['Entregado', 'neutro'],
  CANCELADO: ['Cancelado', 'error'],
};

const FACTURA: Record<string, [string, string]> = {
  EMITIDA: ['Emitida', 'alerta'],
  PAGADA: ['Pagada', ''],
  ANULADA: ['Anulada', 'error'],
};

const MOVIMIENTO: Record<string, string> = {
  ANTICIPO: 'Anticipo', ABONO: 'Abono', SALDO: 'Saldo', PAGO_FINAL: 'Pago final', REEMBOLSO: 'Reembolso',
};

const DOCUMENTO: Record<string, string> = { FE: 'Factura electrónica', TE: 'Tiquete electrónico', NC: 'Nota de crédito' };

const DESTINO: Record<string, string> = { HABITACION: 'Habitación', RESTAURANTE: 'Restaurante', PISCINA: 'Piscina' };

export const estadoReserva = (e: string) => t(RESERVA[e]?.[0] ?? e);
export const claseReserva = (e: string) => RESERVA[e]?.[1] ?? 'neutro';
export const estadoPedido = (e: string) => t(PEDIDO[e]?.[0] ?? e);
export const clasePedido = (e: string) => PEDIDO[e]?.[1] ?? 'neutro';
export const estadoFactura = (e: string) => t(FACTURA[e]?.[0] ?? e);
export const claseFactura = (e: string) => FACTURA[e]?.[1] ?? 'neutro';
export const movimiento = (tipo: string) => t(MOVIMIENTO[tipo] ?? tipo);
export const documento = (tipo: string) => t(DOCUMENTO[tipo] ?? tipo);
export const destino = (d: string) => t(DESTINO[d] ?? d);
