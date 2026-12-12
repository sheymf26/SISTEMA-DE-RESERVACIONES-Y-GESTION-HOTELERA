import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';
import { SessionUser } from '../../core/models/user';
import { NotificationSummary, NotificationsApiService, costaRicaDay, monthDays, utcDate } from './notifications-api.service';
import { DeliveryEvent, NotificationsStreamService } from './notifications-stream.service';
import { Observable, Subject } from 'rxjs';

describe('Calendario de notificaciones en Costa Rica', () => {
  it('conserva el día de Costa Rica aunque UTC ya sea el siguiente', () => expect(costaRicaDay(new Date('2026-12-12T02:00:00Z'))).toBe('2026-12-11'));
  it('cambia el día a medianoche de Costa Rica', () => expect(costaRicaDay(new Date('2026-12-12T06:00:00Z'))).toBe('2026-12-12'));
  it('genera febrero bisiesto sin fechas inexistentes', () => {
    expect(monthDays('2028-02').filter(Boolean)).toHaveLength(29);
    expect(monthDays('2027-02').filter(Boolean)).toHaveLength(28);
  });
  it('alinea lunes a domingo y conserva fechas al navegar entre años', () => {
    const days = monthDays('2027-01'); expect(days).toHaveLength(42); expect(days[4]).toBe('2027-01-01'); expect(days.filter(Boolean).at(-1)).toBe('2027-01-31');
  });
  it('interpreta fechas SQL UTC sin sustituir una zona explícita', () => {
    expect(utcDate('2026-12-11T12:00:00')).toBe('2026-12-11T12:00:00Z');
    expect(utcDate('2026-12-11T12:00:00Z')).toBe('2026-12-11T12:00:00Z');
    expect(utcDate('2026-12-11T12:00:00-06:00')).toBe('2026-12-11T12:00:00-06:00');
  });
});
const summary: NotificationSummary = { sinLeer: 3, hoy: 4, ayer: 0, importantes: 1, leidas: 1, ultimoId: 10, huella: 4, modulos: [{ modulo: 'cocina', cantidad: 2 }] };
const user: SessionUser = { id: '12', username: 'prueba', firstName: 'Prueba', roleLabel: 'Cocina', roles: ['COCINERO'] };
describe('Una sincronización centralizada por sesión', () => {
  let http: HttpTestingController; let service: NotificationsApiService;
  const current = signal<SessionUser | null>(null);
  const passwordPending = signal(false);
  let streams: Subject<DeliveryEvent>[]; let active: number;
  const transport = { connect: vi.fn() };
  beforeEach(() => {
    current.set(null); passwordPending.set(false); streams = []; active = 0;
    transport.connect.mockReset().mockImplementation(() => new Observable<DeliveryEvent>(subscriber => {
      const source = new Subject<DeliveryEvent>(); streams.push(source); active++;
      const sub = source.subscribe(subscriber); return () => { sub.unsubscribe(); active--; };
    }));
    TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting(), { provide: SESSION_GATEWAY, useValue: { user: current, mustChangePassword: passwordPending } }, { provide: NotificationsStreamService, useValue: transport }] });
    http = TestBed.inject(HttpTestingController); service = TestBed.inject(NotificationsApiService); TestBed.tick();
  });
  afterEach(() => { TestBed.resetTestingModule(); http.verify(); });
  function connect() { current.set(user); TestBed.tick(); }
  function send(value = summary) { streams.at(-1)!.next({ type: 'state', value: { resumen: value, revisionCocina: 'r1' } }); }
  it('no consulta avisos sin sesión y comparte contadores reales entre consumidores', async () => {
    expect(transport.connect).not.toHaveBeenCalled(); connect(); send();
    expect(service.unread()).toBe(3); expect(service.count('cocina')).toBe(2); expect(service.count('aprobaciones')).toBe(0);
    send(); http.expectNone('/api/notificaciones/resumen'); expect(active).toBe(1);
    expect(service.revision()).toBe(1); // No refrescar la lista sin cambios.
  });
  it('reutiliza un flujo para los consumidores y no crea sondeos de resumen adicionales', () => {
    connect(); const same = TestBed.inject(NotificationsApiService); send();
    expect(same).toBe(service); expect(transport.connect).toHaveBeenCalledTimes(1); expect(active).toBe(1); http.expectNone('/api/notificaciones/resumen');
  });
  it('conserva el último resultado al desconectarse y recupera los cambios al reconectar', async () => {
    connect(); send(); streams.at(-1)!.next({ type: 'offline' });
    expect(service.disconnected()).toBe(true); expect(service.unread()).toBe(3);
    send({ ...summary, sinLeer: 4, ultimoId: 11 });
    expect(service.disconnected()).toBe(false); expect(service.unread()).toBe(4); expect(service.revision()).toBe(2);
  });
  it('cancela peticiones y limpia avisos al cerrar sesión o cambiar de usuario', async () => {
    connect(); send(); const old = streams[0];
    current.set(null); TestBed.tick(); expect(active).toBe(0); expect(service.summary()).toBeNull();
    current.set({ ...user, id: '13' }); TestBed.tick();
    old.next({ type: 'state', value: { resumen: summary, revisionCocina: 'privada' } }); expect(service.summary()).toBeNull();
    send({ ...summary, sinLeer: 0 }); expect(service.unread()).toBe(0); expect(active).toBe(1);
  });
  it('renovar el objeto de sesión del mismo usuario no reinicia las consultas', async () => {
    connect(); send(); current.set({ ...user }); TestBed.tick(); expect(transport.connect).toHaveBeenCalledTimes(1);
    expect(service.unread()).toBe(3);
  });
  it('espera al cambio de contraseña obligatorio y descarta estados cuando se revoca el flujo', () => {
    passwordPending.set(true); connect(); expect(active).toBe(0);
    passwordPending.set(false); TestBed.tick(); send(); expect(service.unread()).toBe(3);
    streams.at(-1)!.next({ type: 'revoked' }); expect(service.summary()).toBeNull(); expect(service.connected()).toBe(false);
  });
  it('usa una consulta de respaldo solo durante la desconexión y la cancela al recuperar el flujo', async () => {
    vi.useFakeTimers();
    try {
      connect(); send(); streams.at(-1)!.next({ type: 'offline' });
      await vi.advanceTimersByTimeAsync(15000);
      http.expectOne('/api/notificaciones/estado').flush({ resumen: { ...summary, modulos: [{ modulo: 'cocina', cantidad: 0 }] }, revisionCocina: 'sin-pendientes' });
      expect(service.count('cocina')).toBe(0); expect(service.connected()).toBe(false); expect(service.disconnected()).toBe(true);
      send(); await vi.advanceTimersByTimeAsync(30000); http.expectNone('/api/notificaciones/estado'); expect(active).toBe(1);
    } finally { vi.useRealTimers(); }
  });
});
