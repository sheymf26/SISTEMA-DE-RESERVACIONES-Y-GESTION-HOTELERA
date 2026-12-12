import { Injectable, InjectionToken, inject } from '@angular/core';
import { Observable } from 'rxjs';
import { Router } from '@angular/router';
import { ApiSessionService } from '../../core/session/api-session.service';
import { PublicConfigurationService } from '../../core/config/public-configuration.service';
import type { NotificationSummary } from './notifications-api.service';

export interface DeliveryState { resumen: NotificationSummary; revisionCocina: string; revisionRecepcion?: string }
export type DeliveryEvent = { type: 'state'; value: DeliveryState } | { type: 'offline' } | { type: 'revoked' };
export const NOTIFICATIONS_FETCH = new InjectionToken<typeof fetch>('NOTIFICATIONS_FETCH', { providedIn: 'root', factory: () => fetch.bind(globalThis) });

// Parser acotado; tolera fragmentos UTF-8, CRLF y latidos. Nunca interpreta texto como código/HTML.
export class NotificationFrames {
  private buffer = '';
  add(chunk: string): { event: string; data: string }[] {
    this.buffer += chunk;
    if (this.buffer.length > 262144) throw new Error('Flujo de avisos inválido.');
    const frames: { event: string; data: string }[] = [];
    while (true) {
      const boundary = /\r?\n\r?\n/.exec(this.buffer);
      if (!boundary) return frames;
      const text = this.buffer.slice(0, boundary.index); this.buffer = this.buffer.slice(boundary.index + boundary[0].length);
      let event = 'message'; const data: string[] = [];
      for (const line of text.split(/\r?\n/)) {
        if (line.startsWith('event:')) event = line.slice(6).trim();
        if (line.startsWith('data:')) data.push(line.slice(5).replace(/^ /, ''));
      }
      if (data.length) frames.push({ event, data: data.join('\n') });
    }
  }
}
function isState(value: unknown): value is DeliveryState {
  if (!value || typeof value !== 'object') return false;
  const v = value as DeliveryState;
  return !!v.resumen && typeof v.revisionCocina === 'string' && typeof v.resumen.huella === 'number' &&
    ['sinLeer','hoy','ayer','importantes','leidas','ultimoId'].every(key => Number.isSafeInteger((v.resumen as unknown as Record<string,unknown>)[key]) && Number((v.resumen as unknown as Record<string,unknown>)[key]) >= 0) &&
    Array.isArray(v.resumen.modulos) && v.resumen.modulos.every(m => typeof m.modulo === 'string' && Number.isSafeInteger(m.cantidad) && m.cantidad >= 0);
}

@Injectable({ providedIn: 'root' })
export class NotificationsStreamService {
  private readonly session = inject(ApiSessionService);
  private readonly config = inject(PublicConfigurationService);
  private readonly fetch = inject(NOTIFICATIONS_FETCH);
  private readonly router = inject(Router);
  connect(): Observable<DeliveryEvent> {
    return new Observable(subscriber => {
      const abort = new AbortController();
      let retry: ReturnType<typeof setTimeout> | undefined;
      let attempt = 0;
      const open = async () => {
        let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
        let received = false;
        let failed = false;
        const started = Date.now();
        const connection = new AbortController();
        const stop = () => connection.abort();
        abort.signal.addEventListener('abort', stop, { once: true });
        let watchdog = setTimeout(stop, 15000);
        const revoked = () => {
          subscriber.next({ type: 'revoked' }); subscriber.complete();
          this.session.clear(); void this.router.navigate(['/login']);
        };
        try {
          const token = await this.session.accessToken();
          if (abort.signal.aborted) return;
          if (!token) { revoked(); return; }
          const response = await this.fetch(this.config.resolve('/api/notificaciones/flujo'), {
            method: 'GET', headers: { Authorization: `Bearer ${token}`, Accept: 'text/event-stream', 'ngsw-bypass': 'true' },
            credentials: 'omit', cache: 'no-store', signal: connection.signal, redirect: 'error',
          });
          if (abort.signal.aborted) return;
          if (response.status === 401 || response.status === 403) { revoked(); return; }
          if (!response.ok || !response.body || !response.headers.get('content-type')?.startsWith('text/event-stream')) throw new Error('Flujo no disponible.');
          reader = response.body.getReader();
          const decoder = new TextDecoder(); const parser = new NotificationFrames();
          clearTimeout(watchdog); watchdog = setTimeout(stop, 35000);
          while (!abort.signal.aborted) {
            const part = await reader.read();
            if (part.done) break;
            clearTimeout(watchdog); watchdog = setTimeout(stop, 35000);
            for (const frame of parser.add(decoder.decode(part.value, { stream: true }))) {
              if (frame.event === 'revocada') { revoked(); return; }
              if (frame.event === 'interrumpida') throw new Error('Flujo interrumpido.');
              if (frame.event !== 'estado') continue;
              const value: unknown = JSON.parse(frame.data);
              if (!isState(value)) throw new Error('Estado de avisos inválido.');
              received = true; subscriber.next({ type: 'state', value });
            }
          }
          if (Date.now() - started < 30000) failed = true;
        } catch { failed = true;
        } finally {
          clearTimeout(watchdog); abort.signal.removeEventListener('abort', stop); connection.abort();
          try { await reader?.cancel(); } catch { /* cierre o pérdida de red */ }
          reader?.releaseLock();
        }
        if (!abort.signal.aborted && !subscriber.closed) {
          if (failed) subscriber.next({ type: 'offline' });
          // Cierre normal a los 90 s: renovar token y recuperar snapshot completo; fallo: espera acotada.
          if (!failed && received) attempt = 0;
          const delay = !failed && received ? 250 : Math.min(30000, 1000 * 2 ** Math.min(attempt++, 5));
          retry = setTimeout(() => void open(), delay);
        }
      };
      void open();
      return () => { abort.abort(); clearTimeout(retry); };
    });
  }
}
