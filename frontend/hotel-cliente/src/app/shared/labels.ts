// Textos y estilos de los estados que devuelve la API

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
  ANTICIPO: 'Anticipo', ABONO: 'Abono', PAGO_FINAL: 'Pago final', REEMBOLSO: 'Reembolso',
};

const DOCUMENTO: Record<string, string> = { FE: 'Factura electrónica', TE: 'Tiquete electrónico', NC: 'Nota de crédito' };

const DESTINO: Record<string, string> = { HABITACION: 'Habitación', RESTAURANTE: 'Restaurante', PISCINA: 'Piscina' };

export const estadoReserva = (e: string) => RESERVA[e]?.[0] ?? e;
export const claseReserva = (e: string) => RESERVA[e]?.[1] ?? 'neutro';
export const estadoPedido = (e: string) => PEDIDO[e]?.[0] ?? e;
export const clasePedido = (e: string) => PEDIDO[e]?.[1] ?? 'neutro';
export const estadoFactura = (e: string) => FACTURA[e]?.[0] ?? e;
export const claseFactura = (e: string) => FACTURA[e]?.[1] ?? 'neutro';
export const movimiento = (t: string) => MOVIMIENTO[t] ?? t;
export const documento = (t: string) => DOCUMENTO[t] ?? t;
export const destino = (d: string) => DESTINO[d] ?? d;
