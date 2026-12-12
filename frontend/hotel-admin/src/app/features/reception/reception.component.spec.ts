import { provideHttpClient } from '@angular/common/http';
import { TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';
import { provideRouter } from '@angular/router';
import { of, Subject } from 'rxjs';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { NotificationsApiService } from '../notifications/notifications-api.service';
import { ReceptionApiService, ReceptionPanel } from './reception-api.service';
import { ReceptionComponent } from './reception.component';

const empty: ReceptionPanel = { fecha: '2026-12-11', consultaUtc: '2026-12-11T20:00:00', llegadas: [], salidas: [], hospedados: [] };
describe('Agenda y seguimiento de Recepción', () => {
 const revision = signal(''); const api = { panel: vi.fn() };
 beforeEach(() => { revision.set(''); vi.clearAllMocks(); api.panel.mockReturnValue(of(empty)); TestBed.configureTestingModule({ providers: [provideHttpClient(), provideRouter([]), { provide: ReceptionApiService, useValue: api }, { provide: ApiSessionService, useValue: { can: () => true } }, { provide: NotificationsApiService, useValue: { receptionRevision: revision } }] }); });
 async function settle() { await Promise.resolve(); await Promise.resolve(); }
 async function setup() { const f = TestBed.createComponent(ReceptionComponent); f.detectChanges(); await f.whenStable(); await settle(); f.detectChanges(); return f; }
 it('solicita hoy al servidor y explica que no reconstruye una estadía histórica', async () => { const f = await setup(); expect(api.panel).toHaveBeenCalledWith(undefined); expect(f.componentInstance.date()).toBe(empty.fecha); expect(f.nativeElement.textContent).toContain('no reconstruye una estadía histórica'); });
 it('descarta una respuesta tardía de otra fecha', async () => { const f = await setup(); const late = new Subject<ReceptionPanel>(); api.panel.mockReturnValueOnce(late); f.componentInstance.pick('2027-01-12'); api.panel.mockReturnValue(of({ ...empty, fecha: '2027-01-13' })); f.componentInstance.pick('2027-01-13'); await settle(); late.next({ ...empty, fecha: '2027-01-12' }); late.complete(); await settle(); expect(f.componentInstance.panel()?.fecha).toBe('2027-01-13'); });
 it('actualiza por el flujo y pospone el refresco mientras hay una confirmación abierta', async () => { const f = await setup(); const n = api.panel.mock.calls.length; f.componentInstance.interacting.set(true); TestBed.tick(); revision.set('otro-pago'); TestBed.tick(); await settle(); expect(api.panel).toHaveBeenCalledTimes(n); f.componentInstance.interacting.set(false); TestBed.tick(); await settle(); expect(api.panel).toHaveBeenCalledTimes(n + 1); });
 it('sigue el nuevo día del servidor sin forzar un día elegido manualmente', async () => { const f = await setup(); api.panel.mockReturnValue(of({ ...empty, fecha: '2026-12-12' })); revision.set('nuevo-dia'); TestBed.tick(); await settle(); expect(f.componentInstance.date()).toBe('2026-12-12'); api.panel.mockReturnValue(of({ ...empty, fecha: '2026-12-10' })); f.componentInstance.pick('2026-12-10'); await settle(); revision.set('otro-cambio'); TestBed.tick(); await settle(); expect(api.panel).toHaveBeenLastCalledWith('2026-12-10'); expect(f.componentInstance.date()).toBe('2026-12-10'); });
});
