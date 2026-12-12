import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { of, throwError } from 'rxjs';
import { HttpErrorResponse } from '@angular/common/http';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../../core/session/api-session.service';
import { ReservationsApiService } from '../../reservations/reservations-api.service';
import { ReceptionApiService } from '../reception-api.service';
import { OperationalState } from '../operational-status.component';
import { StayActionsComponent } from './stay-actions.component';

const operationFixture: OperationalState = { idReserva: 1, estadoReserva: 'CONFIRMADA', situacion: 'LLEGADA_ATRASADA', estadoPago: 'PAGO_PENDIENTE', saldoPorCobrar: 70000, saldoAFavor: 0,
 entradaPrevistaUtc: '2026-12-12T21:00:00', salidaPrevistaUtc: '2026-12-14T18:00:00', checkInRealUtc: null, checkOutRealUtc: null, noShowRealUtc: null,
 historialLegado: false, puedeCheckIn: false, puedeNoShow: true, consultaUtc: '2026-12-13T20:00:00', porcentajeNoShow: 50, retencionNoShow: 15000 };

describe('Confirmación revisada de ausencia', () => {
 const review = { idReserva: 1, codigoReserva: 'PRUEBA', estado: 'CONFIRMADA', montoPagado: 30000, operacion: { ...operationFixture, puedeNoShow: true } };
 const reception = { noShow: vi.fn() }; const reservations = { get: vi.fn() };
 beforeEach(() => {
  vi.clearAllMocks(); reception.noShow.mockReturnValue(of({ ...review, estado: 'NO_SHOW' })); reservations.get.mockReturnValue(of(review));
  TestBed.configureTestingModule({ providers: [provideRouter([]), { provide: ReceptionApiService, useValue: reception }, { provide: ReservationsApiService, useValue: reservations }, { provide: ApiSessionService, useValue: { can: () => true } }] });
 });
 async function setup() { const f = TestBed.createComponent(StayActionsComponent); f.componentRef.setInput('stay', review); f.detectChanges(); f.componentInstance.open('no-show'); await f.whenStable(); await Promise.resolve(); await Promise.resolve(); f.detectChanges(); return f; }
 it('exige explicar la comprobación antes de enviar una decisión irreversible', async () => { const f = await setup(); f.componentInstance.noShowReason = 'Corto'; await f.componentInstance.noShow(); expect(reception.noShow).not.toHaveBeenCalled(); expect(f.componentInstance.action.error()).toContain('10 caracteres'); });
 it('envía el dinero y porcentaje efectivamente revisados y no anuncia una transferencia', async () => { const f = await setup(); f.componentInstance.noShowReason = 'Comprobación de ausencia realizada'; await f.componentInstance.noShow(); expect(reception.noShow).toHaveBeenCalledWith(1, 'Comprobación de ausencia realizada', 30000, 50); expect(f.componentInstance.action.notice()).toContain('no se transfirió dinero'); });
 it('mantiene la confirmación abierta y permite actualizar un resumen que recibió conflicto', async () => { const f = await setup(); f.componentInstance.noShowReason = 'Comprobación de ausencia realizada'; reception.noShow.mockReturnValueOnce(throwError(() => new HttpErrorResponse({ status: 409, error: { detail: 'Cambiaron los pagos; actualice el resumen.' } }))); await f.componentInstance.noShow(); expect(f.componentInstance.dialog()).toBe('no-show'); expect(f.componentInstance.action.notice()).toBe(''); reservations.get.mockReturnValueOnce(of({ ...review, montoPagado: 40000 })); await f.componentInstance.refreshNoShow(); expect(f.componentInstance.absence()?.montoPagado).toBe(40000); expect(f.componentInstance.noShowReason).toBe('Comprobación de ausencia realizada'); });
});
