import { TestBed } from '@angular/core/testing';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { today } from '../../shared/format';
import { OperationalState, OperationalStatusComponent } from './operational-status.component';

export const operationFixture: OperationalState = { idReserva: 1, estadoReserva: 'CONFIRMADA', situacion: 'RESERVA_FUTURA', estadoPago: 'PAGO_COMPLETO', saldoPorCobrar: 0, saldoAFavor: 0,
 entradaPrevistaUtc: '2026-12-12T21:00:00', salidaPrevistaUtc: '2026-12-14T18:00:00', checkInRealUtc: null, checkOutRealUtc: null, noShowRealUtc: null,
 historialLegado: false, puedeCheckIn: false, puedeNoShow: false, consultaUtc: '2026-12-11T20:00:00', porcentajeNoShow: 50, retencionNoShow: 15000 };
describe('Presentación de estados operativos', () => {
 afterEach(() => vi.useRealTimers());
 function render(change: Partial<OperationalState> = {}) { const f = TestBed.createComponent(OperationalStatusComponent); f.componentRef.setInput('state', { ...operationFixture, ...change }); f.componentRef.setInput('detailed', true); f.detectChanges(); return f.nativeElement as HTMLElement; }
 it('separa una reserva futura completamente pagada de un huésped hospedado', () => { const el = render(); expect(el.textContent).toContain('Llegada futura'); expect(el.textContent).toContain('Pago completo'); expect(el.textContent).not.toContain('Hospedado'); });
 it('muestra llegada atrasada sin inferir ingreso por la fecha', () => { const el = render({ situacion: 'LLEGADA_ATRASADA', estadoPago: 'PAGO_PENDIENTE', saldoPorCobrar: 140000 }); expect(el.textContent).toContain('Llegada atrasada'); expect(el.textContent).toContain('Por cobrar'); expect(el.textContent).not.toContain('Check-in real:'); });
 it('convierte horas UTC a Costa Rica, sin usar la zona del dispositivo', () => { expect(render().textContent).toContain('12/12/2026 15:00'); expect(render().textContent).toContain('14/12/2026 12:00'); });
 it('no inventa fechas precisas para un movimiento legado', () => { const el = render({ situacion: 'HOSPEDADO', estadoReserva: 'CHECKIN', historialLegado: true }); expect(el.textContent).toContain('fecha exacta del movimiento anterior no está disponible'); expect(el.textContent).not.toContain('Check-in real:'); });
 it('distingue una ausencia legada de una confirmación nueva', () => { expect(render({ situacion: 'NO_SHOW_LEGADO', estadoReserva: 'NO_SHOW', historialLegado: true, estadoPago: 'REVISION_AUSENCIA' }).textContent).toContain('Ausencia registrada previamente'); });
 it('distingue reembolso interno y transferencia real', () => { const el = render({ situacion: 'NO_SHOW', estadoPago: 'REEMBOLSO_PENDIENTE', saldoAFavor: 15000 }); expect(el.textContent).toContain('Reembolso pendiente'); expect(el.textContent).toContain('sin transferencia automática'); });
 it('calcula el día del hotel incluso a ambos lados de medianoche UTC', () => { vi.useFakeTimers(); vi.setSystemTime(new Date('2026-12-12T02:00:00Z')); expect(today()).toBe('2026-12-11'); vi.setSystemTime(new Date('2026-12-12T06:00:00Z')); expect(today()).toBe('2026-12-12'); });
});
