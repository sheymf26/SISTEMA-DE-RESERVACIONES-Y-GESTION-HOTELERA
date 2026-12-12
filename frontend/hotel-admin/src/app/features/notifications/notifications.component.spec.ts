import { TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';
import { provideRouter } from '@angular/router';
import { Subject, of } from 'rxjs';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { HotelNotification, NotificationsApiService } from './notifications-api.service';
import { NotificationsComponent } from './notifications.component';

const item: HotelNotification = { idNotificacion: 1, tipo: 'PEDIDO', prioridad: 'IMPORTANTE', titulo: '<script>no ejecutar</script>', descripcion: 'Pedido #7 · PENDIENTE',
  departamento: 'Cocina', ruta: 'cocina', fechaCreacionUtc: '2026-12-11T12:00:00', fechaProgramadaUtc: null, fechaCancelacionUtc: null,
  fechaLecturaUtc: null, fechaCalendario: '2026-12-11', disponible: true, totalRegistros: 1 };
describe('Centro de notificaciones', () => {
  const api = {
    revision: signal(0), summary: signal({ sinLeer: 1, ultimoId: 1 }), disconnected: signal(false), unread: () => 1,
    list: vi.fn(() => of([item])), calendar: vi.fn(() => of([])), read: vi.fn(() => of(undefined)), readAll: vi.fn(() => of(undefined)),
    refresh: vi.fn(() => of({ sinLeer: 0, ultimoId: 1 })), acceptSummary: vi.fn(), reminder: vi.fn(() => of(1)), cancel: vi.fn(() => of(undefined)),
  };
  beforeEach(() => {
    vi.clearAllMocks(); api.list.mockImplementation(() => of([item])); api.calendar.mockImplementation(() => of([]));
    TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: NotificationsApiService, useValue: api },
      { provide: ApiSessionService, useValue: { user: signal({ id: '1', roles: ['COCINERO'], permissions: [{ modulo: 'COCINA', puedeVer: true }] }) } }] });
  });
  async function setup() { const f = TestBed.createComponent(NotificationsComponent); f.detectChanges(); await f.whenStable(); await Promise.resolve(); await Promise.resolve(); f.detectChanges(); return f; }
  it('presenta texto escapado y nunca interpreta contenido de avisos como HTML', async () => {
    const f = await setup(); expect(f.nativeElement.textContent).toContain(item.titulo); expect(f.nativeElement.querySelector('script')).toBeNull();
    expect(f.nativeElement.textContent).toContain('Marcar un aviso como leído no acepta pedidos');
  });
  it('filtra por fecha sin confundirla con la fecha de creación', async () => {
    const f = await setup(); f.componentInstance.selectDay('2027-01-15'); await f.whenStable();
    expect(api.list).toHaveBeenLastCalledWith(expect.objectContaining({ fecha: '2027-01-15', vista: 'TODAS', pagina: 1 }));
    f.componentInstance.setView('SIN_LEER'); await f.whenStable(); expect(f.componentInstance.selectedDay()).toBe('');
  });
  it('ignora una respuesta de filtros anteriores que llega tarde', async () => {
    const f = await setup(); const late = new Subject<HotelNotification[]>(); api.list.mockReturnValueOnce(late);
    const old = f.componentInstance.load(); f.componentInstance.setView('LEIDAS'); await f.whenStable();
    late.next([{ ...item, idNotificacion: 99 }]); late.complete(); await old;
    expect(f.componentInstance.items()[0].idNotificacion).toBe(1);
  });
  it('marca lectura sin enviar cambios de estado al módulo asociado', async () => {
    const f = await setup(); await f.componentInstance.read(item);
    expect(api.read).toHaveBeenCalledWith(1); expect(api.list).toHaveBeenCalled();
  });
  it('solo ofrece enlaces del catálogo de módulos autorizados', async () => {
    const f = await setup(); expect(f.componentInstance.link(item)).toBe('/cocina');
    expect(f.componentInstance.link({ ...item, ruta: 'https://externo.invalid' })).toBeNull();
    expect(f.componentInstance.link({ ...item, ruta: 'usuarios-y-permisos' })).toBeNull();
  });
  it('convierte recordatorios de Costa Rica a UTC', async () => {
    const f = await setup(); const c = f.componentInstance;
    c.title = 'Revisión'; c.description = 'Recordatorio de prueba'; c.scheduled = '2027-01-15T09:30';
    await c.createReminder(); expect(api.reminder).toHaveBeenCalledWith(expect.objectContaining({ fechaProgramadaUtc: '2027-01-15T15:30:00.000Z' }));
  });
});
