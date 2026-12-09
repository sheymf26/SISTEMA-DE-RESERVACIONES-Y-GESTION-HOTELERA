import { signal } from '@angular/core';
import { apiError } from '../core/session/api-session.service';
import { announceApproval, pendingApproval } from './approval/approval';

// Estado de una operación contra la API: ocupado, error y aviso de éxito
export class ApiAction {
  readonly busy = signal(false);
  readonly error = signal('');
  readonly notice = signal('');

  // Ejecuta la operación una sola vez a la vez; devuelve false si falló
  async run(work: () => Promise<unknown>, success = ''): Promise<boolean> {
    if (this.busy()) return false;
    this.busy.set(true);
    this.error.set('');
    this.notice.set('');
    try {
      await work();
      this.notice.set(success);
      return true;
    } catch (error) {
      // Un cambio que quedó pendiente del Jefe General no es un error: lo demás se guardó
      const approval = pendingApproval(error);
      if (approval !== null) {
        announceApproval(approval, apiError(error));
        this.notice.set(apiError(error));
        return true;
      }
      this.error.set(apiError(error));
      return false;
    } finally {
      this.busy.set(false);
    }
  }

  fail(message: string): void {
    this.notice.set('');
    this.error.set(message);
  }

  reset(): void {
    this.error.set('');
    this.notice.set('');
  }
}

// Tono visual (clase de .badge) para los estados que devuelve la BD
const TONES: Record<string, string> = {
  DISPONIBLE: 'ok', CONFIRMADA: 'ok', CONFIRMADO: 'ok', PAGADA: 'ok', ACEPTADA: 'ok', ENTREGADO: 'ok',
  APROBADA: 'ok', ACTIVA: 'ok', ACTIVO: 'ok', PAGADO: 'ok', LIMPIA: 'ok', FINALIZADA: 'ok', LISTO: 'ok',
  PENDIENTE: 'warn', LIMPIEZA: 'warn', BORRADOR: 'warn', EMITIDA: 'warn', ENVIADA: 'warn',
  EN_PREPARACION: 'warn', EMPAQUETADO: 'info', EN_CAMINO: 'info', VENCIDO: 'warn', VENCIDA: 'bad',
  EN_LIMPIEZA: 'info', EN_PROCESO: 'info', OCUPADO: 'info', ALTA: 'warn', URGENTE: 'bad',
  OCUPADA: 'info', CHECKIN: 'info', CHECKOUT: '',
  MANTENIMIENTO: 'bad', FUERA_SERVICIO: 'bad', CANCELADA: 'bad', CANCELADO: 'bad', ANULADA: 'bad',
  ANULADO: 'bad', RECHAZADA: 'bad', EXPIRADA: 'bad', NO_SHOW: 'bad', REVOCADA: 'bad', INACTIVO: 'bad',
};
export function tone(state: string | null | undefined): string {
  return TONES[state ?? ''] ?? '';
}

// "EN_PREPARACION" → "En preparación" para mostrar estados sin etiqueta propia
const WORDS: Record<string, string> = {
  PREPARACION: 'preparación', HABITACION: 'habitación', SERVICIO: 'servicio', DANO: 'daño',
  OBSTRUCCION: 'obstrucción', AUTOMOVIL: 'automóvil', MICROBUS: 'microbús', EXCEPCIONAL: 'excepcional',
  DEVOLUCION: 'devolución', CANCELACION: 'cancelación', PARAMETRO: 'parámetro', CONFIGURACION: 'configuración',
};
export function humanize(state: string | null | undefined): string {
  if (!state) return '';
  const text = state
    .split('_')
    .map((w) => WORDS[w] ?? w.toLowerCase())
    .join(' ');
  return text.charAt(0).toUpperCase() + text.slice(1);
}
