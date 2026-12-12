import { TestBed } from '@angular/core/testing';
import { provideRouter, Router } from '@angular/router';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { PublicConfigurationService } from '../../core/config/public-configuration.service';
import { DeliveryEvent, NOTIFICATIONS_FETCH, NotificationFrames, NotificationsStreamService } from './notifications-stream.service';

describe('Tramas de avisos', () => {
  it('recompone fragmentos, latidos y CRLF sin perder o repetir estados', () => {
    const p = new NotificationFrames(); expect(p.add(': activo\r\n\r\nevent: esta')).toEqual([]);
    expect(p.add('do\r\ndata: {"a":1}\r\n\r\n')).toEqual([{ event: 'estado', data: '{"a":1}' }]); expect(p.add('')).toEqual([]);
  });
  it('acota el tamaño de una trama incompleta', () => expect(() => new NotificationFrames().add('x'.repeat(262145))).toThrow());
});
describe('Transporte protegido de notificaciones', () => {
  let transport: NotificationsStreamService; let fetcher: ReturnType<typeof vi.fn>; let controller: ReadableStreamDefaultController<Uint8Array>;
  const auth = { accessToken: vi.fn(async () => 'credencial-efimera-de-prueba'), clear: vi.fn() };
  const data = { resumen: { sinLeer: 1, hoy: 1, ayer: 0, importantes: 1, leidas: 0, ultimoId: 1, huella: 3, modulos: [{ modulo: 'cocina', cantidad: 1 }] }, revisionCocina: 'a' };
  let stop: (() => void) | undefined;
  beforeEach(() => {
    vi.useFakeTimers(); vi.clearAllMocks(); auth.accessToken.mockResolvedValue('credencial-efimera-de-prueba');
    fetcher = vi.fn(async (_url, options: RequestInit) => ({ ok: true, status: 200, headers: new Headers({ 'content-type': 'text/event-stream' }),
      body: new ReadableStream<Uint8Array>({ start(c) { controller = c; options.signal?.addEventListener('abort', () => { try { c.error(new Error('Aborted')); } catch {} }); } }) }));
    TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: ApiSessionService, useValue: auth },
      { provide: PublicConfigurationService, useValue: { resolve: () => 'https://backend.example/api/notificaciones/flujo' } }, { provide: NOTIFICATIONS_FETCH, useValue: fetcher }] });
    vi.spyOn(TestBed.inject(Router), 'navigate').mockResolvedValue(true); transport = TestBed.inject(NotificationsStreamService);
  });
  afterEach(async () => { stop?.(); stop = undefined; await Promise.resolve(); vi.useRealTimers(); TestBed.resetTestingModule(); });
  async function connect() { const received: DeliveryEvent[] = []; const sub = transport.connect().subscribe(e => received.push(e)); stop = () => sub.unsubscribe(); await vi.advanceTimersByTimeAsync(0); return received; }
  async function state() { controller.enqueue(new TextEncoder().encode('event: estado\ndata: ' + JSON.stringify(data) + '\n\n')); await vi.advanceTimersByTimeAsync(0); }
  it('usa Authorization en cabecera, omite cookies y caché y no pone credenciales en la URL', async () => {
    const events = await connect(); await state(); const [url, options] = fetcher.mock.calls[0];
    expect(url).not.toContain('credencial'); expect(options.headers.Authorization).toBe('Bearer credencial-efimera-de-prueba');
    expect(options.credentials).toBe('omit'); expect(options.cache).toBe('no-store'); expect(options.headers['ngsw-bypass']).toBe('true'); expect(events[0]).toEqual({ type: 'state', value: data });
  });
  it('aborta inmediatamente al cerrar sesión y no vuelve a conectar', async () => {
    await connect(); const signal = fetcher.mock.calls[0][1].signal as AbortSignal; stop?.(); stop = undefined; await vi.advanceTimersByTimeAsync(60000);
    expect(signal.aborted).toBe(true); expect(fetcher).toHaveBeenCalledTimes(1);
  });
  it('recupera un snapshot tras desconexión usando reconexión acotada', async () => {
    const events = await connect(); await state(); controller.error(new Error('Sin red')); await vi.advanceTimersByTimeAsync(0); expect(events.at(-1)?.type).toBe('offline');
    await vi.advanceTimersByTimeAsync(999); expect(fetcher).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(1); expect(fetcher).toHaveBeenCalledTimes(2); await state(); expect(events.at(-1)?.type).toBe('state');
  });
  it('cierra una conexión sin latidos y vuelve a intentar sin abrir flujos simultáneos', async () => {
    const events = await connect(); await vi.advanceTimersByTimeAsync(35000); expect(events.at(-1)?.type).toBe('offline');
    expect((fetcher.mock.calls[0][1].signal as AbortSignal).aborted).toBe(true);
    await vi.advanceTimersByTimeAsync(1000); expect(fetcher).toHaveBeenCalledTimes(2);
  });
  it('rechaza una sesión revocada sin reintentar con la misma credencial', async () => {
    fetcher.mockResolvedValueOnce({ ok: false, status: 401 }); const events = await connect(); await vi.advanceTimersByTimeAsync(60000);
    expect(events.at(-1)?.type).toBe('revoked'); expect(auth.clear).toHaveBeenCalled(); expect(fetcher).toHaveBeenCalledTimes(1);
  });
});
