import { TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';
import { SessionUser } from '../../core/models/user';
import { NotificationsApiService } from '../notifications/notifications-api.service';
import { KITCHEN_AUDIO_CONTEXT, KitchenAlertsService } from './kitchen-alerts.service';

describe('Alerta persistente de Cocina compartida', () => {
  const user = signal<SessionUser | null>(null); const pending = signal(0); const unread = signal(0);
  const chef: SessionUser = { id: '1', firstName: 'Prueba', username: 'prueba', roles: ['COCINERO'], roleLabel: 'Cocina', permissions: [{ modulo: 'COCINA', puedeVer: true }] };
  let service: KitchenAlertsService; let audio: any; let factory: ReturnType<typeof vi.fn>;
  beforeEach(() => {
    vi.useFakeTimers(); user.set(chef); pending.set(0); unread.set(0);
    audio = { state: 'running', currentTime: 0, destination: {}, onstatechange: null,
      resume: vi.fn(async () => {}), close: vi.fn(async () => {}), createOscillator: vi.fn(() => ({ frequency: { value: 0 }, connect: vi.fn(), disconnect: vi.fn(), start: vi.fn(), stop: vi.fn(), onended: null })),
      createGain: vi.fn(() => ({ gain: { setValueAtTime: vi.fn(), linearRampToValueAtTime: vi.fn() }, connect: vi.fn(), disconnect: vi.fn() })) };
    factory = vi.fn(() => audio);
    TestBed.configureTestingModule({ providers: [{ provide: SESSION_GATEWAY, useValue: { user } },
      { provide: NotificationsApiService, useValue: { count: () => pending(), unread } }, { provide: KITCHEN_AUDIO_CONTEXT, useValue: factory }] });
    service = TestBed.inject(KitchenAlertsService); TestBed.tick();
  });
  afterEach(() => { TestBed.resetTestingModule(); vi.useRealTimers(); });
  async function time(ms: number) { await vi.advanceTimersByTimeAsync(ms); TestBed.tick(); }
  async function activate(count = 2) { pending.set(count); TestBed.tick(); await service.enable(); TestBed.tick(); }
  it('necesita activación del usuario y reutiliza un único contexto', async () => {
    pending.set(2); TestBed.tick(); await time(24000); expect(factory).not.toHaveBeenCalled();
    await service.enable(); TestBed.tick(); expect(audio.createOscillator).toHaveBeenCalledTimes(3);
    expect(TestBed.inject(KitchenAlertsService)).toBe(service); expect(factory).toHaveBeenCalledTimes(1);
    await time(8000); expect(audio.createOscillator).toHaveBeenCalledTimes(6);
  });
  it('leer un aviso o aceptar solo un pedido no detiene los otros pendientes', async () => {
    await activate(2); unread.set(0); TestBed.tick(); await time(8000); expect(audio.createOscillator).toHaveBeenCalledTimes(6);
    pending.set(1); TestBed.tick(); await time(8000); expect(audio.createOscillator).toHaveBeenCalledTimes(9);
    pending.set(0); TestBed.tick(); await time(16000); expect(audio.createOscillator).toHaveBeenCalledTimes(9);
    pending.set(1); TestBed.tick(); expect(audio.createOscillator).toHaveBeenCalledTimes(12);
  });
  it('silencia temporalmente y reanuda si todavía hay pedidos, sin cambiar su estado', async () => {
    await activate(); service.mute(); TestBed.tick(); await time(119000);
    expect(audio.createOscillator).toHaveBeenCalledTimes(3); expect(pending()).toBe(2);
    await time(1000); expect(service.muted()).toBe(false); expect(audio.createOscillator).toHaveBeenCalledTimes(6);
  });
  it('el volumen cero silencia y puede restaurarse sin recrear el contexto', async () => {
    await activate(); service.setVolume(0); TestBed.tick(); await time(16000); expect(audio.createOscillator).toHaveBeenCalledTimes(3);
    service.setVolume(75); TestBed.tick(); expect(audio.createOscillator).toHaveBeenCalledTimes(6); expect(factory).toHaveBeenCalledTimes(1);
  });
  it('informa un bloqueo del navegador sin declarar el audio activado', async () => {
    audio.resume.mockRejectedValueOnce(new Error('Autoplay bloqueado')); await activate();
    expect(service.enabled()).toBe(false); expect(service.blocked()).toBe(true); expect(audio.createOscillator).not.toHaveBeenCalled();
  });
  it('detiene la cadencia si el navegador suspende el contexto y permite reactivarlo', async () => {
    await activate(); audio.state = 'suspended'; audio.onstatechange(); TestBed.tick(); await time(16000);
    expect(audio.createOscillator).toHaveBeenCalledTimes(3); expect(service.blocked()).toBe(true);
    audio.resume.mockImplementation(async () => { audio.state = 'running'; }); await service.enable(); TestBed.tick(); expect(service.blocked()).toBe(false); expect(audio.createOscillator).toHaveBeenCalledTimes(6);
  });
  it('cierra audio y no hereda el turno al cambiar de usuario', async () => {
    await activate(); user.set({ ...chef, id: '2' }); TestBed.tick(); expect(audio.close).toHaveBeenCalledTimes(1); expect(service.enabled()).toBe(false);
    await time(16000); expect(audio.createOscillator).toHaveBeenCalledTimes(3);
  });
  it('no activa audio para un usuario sin responsabilidades de Cocina', async () => {
    user.set({ ...chef, permissions: [] }); TestBed.tick(); await service.enable(); expect(factory).not.toHaveBeenCalled();
  });
});
