import { TestBed } from '@angular/core/testing';
import { ActivatedRoute } from '@angular/router';
import { signal } from '@angular/core';
import { of, throwError } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { NotificationsApiService } from '../notifications/notifications-api.service';
import { ReceptionApiService } from '../reception/reception-api.service';
import { KitchenApiService, OrderTracking } from './kitchen-api.service';
import { OrdersBoardComponent } from './orders-board.component';

const order: OrderTracking = { idPedido: 1, idReservaHabitacion: 1, habitacion: 'PRUEBA', estado: 'PENDIENTE', etapa: 1, fechaPedido: '2026-12-11T12:00:00', subtotal: 1000, cargoServicio: 0, impuesto: 0, total: 1000, minutosRestantes: null, horaEstimadaEntrega: null, progreso: null, puedeCancelarse: true };
describe('Tablero de Cocina conectado', () => {
  const revision = signal(''); const connected = signal(false);
  const api = { orders: vi.fn(), setStatus: vi.fn() };
  beforeEach(() => {
    revision.set(''); connected.set(false); vi.clearAllMocks();
    api.orders.mockImplementation(() => of({ total: 1, pagina: 1, tamano: 100, items: [order] }));
    TestBed.configureTestingModule({ providers: [
      { provide: ActivatedRoute, useValue: { snapshot: { routeConfig: { path: 'cocina' } } } },
      { provide: ApiSessionService, useValue: { can: () => true } }, { provide: KitchenApiService, useValue: api },
      { provide: ReceptionApiService, useValue: {} }, { provide: NotificationsApiService, useValue: { kitchenRevision: revision, connected, disconnected: signal(false) } },
    ] });
  });
  async function setup() { const f = TestBed.createComponent(OrdersBoardComponent); f.detectChanges(); await f.whenStable(); await Promise.resolve(); await Promise.resolve(); f.detectChanges(); return f; }
  it('recupera cambios recibidos del flujo sin esperar treinta segundos ni recargar la página', async () => {
    const f = await setup(); expect(f.componentInstance.orders()[0].estado).toBe('PENDIENTE');
    api.orders.mockReturnValue(of({ total: 1, pagina: 1, tamano: 100, items: [{ ...order, estado: 'CONFIRMADO' }] }));
    connected.set(true); revision.set('pedido-aceptado'); TestBed.tick(); await f.whenStable(); await Promise.resolve(); await Promise.resolve();
    expect(f.componentInstance.orders()[0].estado).toBe('CONFIRMADO'); expect(f.componentInstance.byStatus('PENDIENTE')).toHaveLength(0);
  });
  it('actualiza el estado tras perder una aceptación simultánea y conserva el mensaje 409', async () => {
    const f = await setup(); api.setStatus.mockReturnValue(throwError(() => new HttpErrorResponse({ status: 409, error: { detail: 'Otro cocinero aceptó el pedido.' } })));
    api.orders.mockReturnValue(of({ total: 1, pagina: 1, tamano: 100, items: [{ ...order, estado: 'CONFIRMADO' }] }));
    await f.componentInstance.advance(order, 'CONFIRMADO'); await f.whenStable(); await Promise.resolve(); await Promise.resolve();
    expect(f.componentInstance.orders()[0].estado).toBe('CONFIRMADO'); expect(f.componentInstance.form.error()).toContain('Otro cocinero');
  });
  it('consulta las páginas restantes en vez de ocultar pedidos después de los primeros cien', async () => {
    api.orders.mockImplementation((_board, _states, _date, page) => of({ total: 101, pagina: page, tamano: 100, items: page === 1 ? Array.from({ length: 100 }, (_, i) => ({ ...order, idPedido: i + 1 })) : [{ ...order, idPedido: 101 }] }));
    const f = await setup(); await Promise.resolve(); f.detectChanges(); expect(f.componentInstance.orders()).toHaveLength(101); expect(api.orders).toHaveBeenCalledWith('cocina', expect.any(String), null, 2);
  });
});
