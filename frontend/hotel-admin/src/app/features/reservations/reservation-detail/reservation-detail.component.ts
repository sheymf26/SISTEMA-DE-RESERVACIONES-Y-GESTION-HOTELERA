import { IdInputDirective } from '../../../shared/input-limits.directive';
import { textError, integerError, decimalError, nameError, identificationError, normalizeId, cleanText } from '../../../shared/validation';
import { CurrencyPipe, DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  input,
  output,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { OperationalStatusComponent } from '../../reception/operational-status.component';
import { watchOperationalChanges } from '../../reception/operational-refresh';
import { Observable, firstValueFrom } from 'rxjs';
import {
  ApiSessionService,
  apiError,
} from '../../../core/session/api-session.service';
import {
  AvailableRoom,
  CancellationQuote,
  Discount,
  Guest,
  GuestData,
  ID_TYPES,
  PAYMENT_METHODS,
  PAYMENT_TYPE_LABELS,
  Payment,
  PaymentMethod,
  PaymentType,
  RESERVATION_STATUS_LABELS,
  ReservationDetail,
  ReservationLine,
  isoDate,
} from '../models/reservation-api';
import { announceApproval } from '../../../shared/approval/approval';
import { positiveMoneyError } from '../../../shared/money';
import { utcInstant } from '../../../shared/format';
import { FiscalDetailsComponent } from '../../billing/fiscal-details.component';
import { FiscalApiService, InvoicePreference } from '../../billing/fiscal-api.service';
import { ExceptionResult, ReservationsApiService } from '../reservations-api.service';

// Panel de acción abierto dentro del detalle (solo uno a la vez)
type Action =
  | { kind: 'pay' }
  | { kind: 'discount' }
  | { kind: 'cancel'; quote: CancellationQuote }
  | { kind: 'refund' }
  | { kind: 'billing' }
  | { kind: 'void'; payment: Payment }
  | { kind: 'occupancy'; line: ReservationLine }
  | { kind: 'change'; line: ReservationLine; rooms: AvailableRoom[] }
  | { kind: 'guest'; line: ReservationLine; guest: Guest | null }
  | { kind: 'xdiscount' }
  | { kind: 'xcancel' }
  | { kind: 'xrefund' };

@Component({
  selector: 'app-reservation-detail',
  standalone: true,
  imports: [IdInputDirective, FormsModule, CurrencyPipe, DatePipe, FiscalDetailsComponent, OperationalStatusComponent],
  templateUrl: './reservation-detail.component.html',
  styleUrl: './reservation-detail.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservationDetailComponent implements OnInit {
  private readonly api = inject(ReservationsApiService);
  private readonly fiscal = inject(FiscalApiService);
  readonly billingPreference = signal<InvoicePreference | null>(null);
  readonly session = inject(ApiSessionService);
  readonly reservationId = input.required<number>();
  readonly changed = output<void>();
  readonly busyChange = output<boolean>();
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly utcInstant = utcInstant;
  readonly paymentLabels = PAYMENT_TYPE_LABELS;
  readonly methods = PAYMENT_METHODS;
  constructor() { watchOperationalChanges(() => void this.reload(), () => this.action() !== null || this.busy() || this.loading()); }
  readonly idTypes = ID_TYPES;
  readonly reservation = signal<ReservationDetail | null>(null);
  readonly action = signal<Action | null>(null);
  readonly discounts = signal<Discount[]>([]);
  readonly loading = signal(true);
  readonly busy = signal(false);
  readonly error = signal('');
  readonly notice = signal('');

  // Formularios de los paneles
  payType: PaymentType = 'ANTICIPO';
  payMethod: PaymentMethod = 'EFECTIVO';
  payAmount = 0;
  payReference = '';
  reason = '';
  refundMethod: PaymentMethod = 'TRANSFERENCIA';
  refundAmount = 0;
  refundState = 'PROCESADA';
  discountId: number | null = null;
  discountCode = '';
  adults = 1;
  children = 0;
  newRoom: number | null = null;
  guest: GuestData = this.emptyGuest();
  // Excepciones (Jefe General)
  readonly refundMethods = ['SINPE', 'TRANSFERENCIA', 'TARJETA', 'EFECTIVO'];
  xType = 'PORCENTAJE';
  xValue = 0;
  xAppliesTo = 'HOSPEDAJE';
  xPenalty = 0;
  xAmount = 0;
  xMethod = 'TRANSFERENCIA';

  readonly editable = computed(() =>
    ['PENDIENTE', 'CONFIRMADA', 'CHECKIN'].includes(this.reservation()?.estado ?? ''),
  );
  // Lo que realmente se debe: tras el check-out, el saldo de la factura (consumos incluidos)
  readonly balanceDue = computed(() => {
    const r = this.reservation();
    if (!r) return 0;
    return r.operacion?.saldoPorCobrar ?? Math.max(r.saldoTotal, 0);
  });
  // Se cobra mientras haya saldo; tras el check-out solo los consumos pendientes
  readonly payable = computed(() =>
    ['PENDIENTE', 'CONFIRMADA', 'CHECKIN', 'CHECKOUT'].includes(this.reservation()?.estado ?? '') && this.balanceDue() > 0,
  );
  readonly cancellable = computed(() =>
    ['PENDIENTE', 'CONFIRMADA'].includes(this.reservation()?.estado ?? ''),
  );
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'RESERVAS'));
  readonly canCancel = computed(() => this.session.can('puedeAnular', 'RESERVAS'));
  readonly canPay = computed(() => this.session.can('puedeCrear', 'FACTURACION'));
  readonly canVoid = computed(() => this.session.can('puedeAnular', 'FACTURACION'));

  ngOnInit(): void {
    void this.reload();
  }

  async reload(): Promise<void> {
    this.loading.set(true);
    this.error.set('');
    try {
      this.reservation.set(await firstValueFrom(this.api.get(this.reservationId())));
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.loading.set(false);
    }
  }

  close(): void {
    this.action.set(null);
    this.error.set('');
  }

  openPay(): void {
    const r = this.reservation();
    if (!r) return;
    // Sugerencia: completar el anticipo si falta; si no, saldar la cuenta
    this.setPayType(r.saldoAnticipo > 0 ? 'ANTICIPO' : 'PAGO_FINAL');
    this.payMethod = 'EFECTIVO';
    this.payReference = '';
    this.open({ kind: 'pay' });
  }
  // Tipos válidos según el saldo: mientras falte anticipo no hay abonos
  availablePayTypes(): PaymentType[] {
    return (this.reservation()?.saldoAnticipo ?? 0) > 0 ? ['ANTICIPO', 'PAGO_FINAL'] : ['ABONO', 'PAGO_FINAL'];
  }

  setPayType(type: PaymentType): void {
    const r = this.reservation();
    this.payType = type;
    if (!r || type === 'REEMBOLSO') return;
    this.payAmount = type === 'ANTICIPO' ? r.saldoAnticipo : this.balanceDue();
  }

  // Mismas reglas que la API (ServicioReservas.ValidarCobro)
  private payError(): string | null {
    const r = this.reservation();
    if (!r || this.payType === 'REEMBOLSO') return null;
    const saldo = this.balanceDue();
    const fmt = (v: number) => '₡' + v.toLocaleString('es-CR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    if (saldo <= 0) return 'La reservación ya está pagada por completo.';
    if (this.payAmount > saldo) return `El monto supera el saldo pendiente de ${fmt(saldo)}.`;
    if (this.payType === 'ANTICIPO' && r.saldoAnticipo <= 0) return 'El anticipo ya está cubierto: registra un abono o el pago final.';
    if (this.payType === 'ANTICIPO' && this.payAmount < r.saldoAnticipo)
      return `El anticipo debe cubrir lo que falta del anticipo: ${fmt(r.saldoAnticipo)}.`;
    if (this.payType === 'ABONO' && r.saldoAnticipo > 0) return `Primero debe cubrirse el anticipo pendiente de ${fmt(r.saldoAnticipo)}.`;
    if (this.payType === 'PAGO_FINAL' && this.payAmount !== saldo)
      return `El pago final debe cubrir todo el saldo pendiente de ${fmt(saldo)}. Para pagar una parte, registra un abono.`;
    return null;
  }

  openAbsenceRefund(): void {
    const r = this.reservation(); if (r?.estado !== 'NO_SHOW' || !r.operacion || r.operacion.saldoAFavor <= 0) return;
    this.payType = 'REEMBOLSO'; this.payAmount = r.operacion.saldoAFavor; this.payMethod = 'TRANSFERENCIA'; this.payReference = 'REGISTRO INTERNO DE AUSENCIA';
    this.open({ kind: 'pay' });
  }

  openDiscount(): void {
    this.discountId = null;
    this.discountCode = '';
    this.open({ kind: 'discount' });
    if (!this.discounts().length)
      this.api.discounts().subscribe({
        next: (list) => this.discounts.set(list.filter((d) => d.activo)),
        error: () => this.discounts.set([]),
      });
  }

  async openCancel(): Promise<void> {
    await this.run(async () => {
      const quote = await firstValueFrom(this.api.cancellationQuote(this.reservationId()));
      this.reason = '';
      this.refundMethod = 'TRANSFERENCIA';
      this.open({ kind: 'cancel', quote });
    }, false);
  }

  openRefund(): void {
    const d = this.reservation()?.devolucionCancelacion;
    if (!d || !['PENDIENTE', 'FALLIDA'].includes(d.estado)) return;
    this.refundAmount = d.maximoReembolsable;
    this.refundState = 'PROCESADA';
    this.reason = '';
    this.open({ kind: 'refund' });
  }
  openBilling(): void {
    this.billingPreference.set(this.reservation()?.preferenciaFacturacion ?? { modalidad: 'NORMAL', idPerfilFiscal: null });
    this.open({ kind: 'billing' });
  }

  // Descuento a la medida, cancelación con menos penalización o devolución mayor al saldo a favor
  openException(kind: 'xdiscount' | 'xcancel' | 'xrefund'): void {
    this.reason = '';
    this.xType = 'PORCENTAJE';
    this.xValue = 0;
    this.xAppliesTo = 'HOSPEDAJE';
    this.xPenalty = 0;
    this.xAmount = 0;
    this.xMethod = 'TRANSFERENCIA';
    this.open({ kind });
  }

  openVoid(payment: Payment): void {
    this.reason = '';
    this.open({ kind: 'void', payment });
  }

  openOccupancy(line: ReservationLine): void {
    this.adults = line.adultos;
    this.children = line.ninos;
    this.open({ kind: 'occupancy', line });
  }

  // Habitaciones libres para el resto de la estadía de la línea
  async openChange(line: ReservationLine): Promise<void> {
    await this.run(async () => {
      const today = isoDate(new Date());
      const from = line.fechaDesde > today ? line.fechaDesde : today;
      const types = await firstValueFrom(
        this.api.availability(from, line.fechaHasta, line.adultos + line.ninos),
      );
      this.reason = '';
      this.newRoom = null;
      this.open({ kind: 'change', line, rooms: types.flatMap((t) => t.habitaciones) });
    }, false);
  }

  openGuest(line: ReservationLine, guest: Guest | null): void {
    this.guest = guest
      ? {
          nombreCompleto: guest.nombreCompleto,
          tipoIdentificacion: guest.tipoIdentificacion,
          identificacion: guest.identificacion,
          esMenor: guest.esMenor,
        }
      : this.emptyGuest();
    this.open({ kind: 'guest', line, guest });
  }

  async submit(): Promise<void> {
    const a = this.action();
    const id = this.reservationId();
    if (!a) return;
    const maxReason = a.kind === 'cancel' ? 300 : ['void', 'change'].includes(a.kind) ? 200 : 500;
    const error = textError(this.reason, 'el motivo', maxReason, false) ?? textError(this.payReference, 'la referencia de pago', 50, false);
    if (error) return this.error.set(error);
    switch (a.kind) {
      case 'pay':
        { const errorMonto = positiveMoneyError(this.payAmount) ?? this.payError(); if (errorMonto) return this.error.set(errorMonto); }
        return this.apply(
          this.api.pay(id, {
            tipoMovimiento: this.payType,
            metodo: this.payMethod,
            monto: this.payAmount,
            referencia: this.payReference.trim() || null,
          }),
          'Pago registrado.',
        );
      case 'discount':
        if (!this.discountId && !this.discountCode.trim())
          return this.error.set('Elige un descuento o escribe un código.');
        return this.apply(
          this.api.discount(id, {
            idDescuento: this.discountId,
            codigo: this.discountId ? null : this.discountCode.trim(),
          }),
          'Descuento aplicado.',
        );
      case 'void':
        if (!this.reason.trim()) return this.error.set('Indica el motivo de la anulación.');
        return this.apply(
          this.api.voidPayment(id, a.payment.idPago, this.reason.trim()),
          'Pago anulado.',
        );
      case 'occupancy':
        { const error = integerError(this.adults, 'Adultos', 1, 8) ?? integerError(this.children, 'Niños', 0, 7); if (error) return this.error.set(error); }
        return this.apply(
          this.api.occupancy(id, a.line.idReservaHabitacion, this.adults, this.children),
          'Ocupación actualizada.',
        );
      case 'change':
        if (!this.reason.trim()) return this.error.set('Indica el motivo del cambio.');
        return this.apply(
          this.api.changeRoom(id, a.line.idReservaHabitacion, this.reason.trim(), this.newRoom),
          'Habitación cambiada.',
        );
      case 'cancel':
        if (!this.reason.trim()) return this.error.set('Indica el motivo de la cancelación.');
        await this.run(async () => {
          await firstValueFrom(this.api.cancel(id, this.reason.trim(), this.refundMethod));
          await this.afterChange('Reservación cancelada.');
        });
        return;
      case 'refund': {
        if (!this.reason.trim()) return this.error.set('Indica el motivo y la evidencia del registro interno.');
        if (this.refundState === 'PROCESADA') {
          const message = positiveMoneyError(this.refundAmount);
          if (message) return this.error.set(message);
          if (this.refundAmount > (this.reservation()?.devolucionCancelacion?.maximoReembolsable ?? 0))
            return this.error.set('El monto solicitado supera el máximo reembolsable.');
        }
        return this.run(async () => {
          await firstValueFrom(this.api.processCancellationRefund(id, {
            monto: this.refundState === 'PROCESADA' ? this.refundAmount : null,
            motivo: this.reason.trim(), estado: this.refundState,
          }));
          await this.afterChange('Estado de devolución actualizado. Registro financiero interno; no realiza una transferencia bancaria.');
        });
      }
      case 'billing': {
        const preference = this.billingPreference();
        if (!preference) return this.error.set('Guarda los datos fiscales antes de confirmar.');
        return this.run(async () => {
          await firstValueFrom(this.fiscal.preference(id, preference));
          await this.afterChange('Preferencia de facturación guardada.');
        });
      }
      case 'xdiscount':
        { const error = positiveMoneyError(this.xValue); if (error) return this.error.set(error); }
        if (!(this.xValue > 0) || (this.xType === 'PORCENTAJE' && this.xValue > 100))
          return this.error.set('Indica un valor válido (porcentaje hasta 100).');
        if (!this.reason.trim()) return this.error.set('Indica el motivo.');
        return this.exception(
          this.api.exceptionalDiscount(id, { tipo: this.xType, valor: this.xValue, aplicaA: this.xAppliesTo, motivo: this.reason.trim() }),
          'Descuento extraordinario aplicado.',
        );
      case 'xcancel':
        { const error = decimalError(this.xPenalty, 'Porcentaje', 0, 100); if (error) return this.error.set(error); }
        if (!(this.xPenalty >= 0 && this.xPenalty <= 100)) return this.error.set('El porcentaje debe estar entre 0 y 100.');
        if (!this.reason.trim()) return this.error.set('Indica el motivo.');
        return this.exception(
          this.api.exceptionalCancel(id, { porcentajePenalizacion: this.xPenalty, motivo: this.reason.trim() }),
          'Reservación cancelada con la penalización indicada.',
        );
      case 'xrefund':
        { const errorMonto = positiveMoneyError(this.xAmount); if (errorMonto) return this.error.set(errorMonto); }
        if (!this.reason.trim()) return this.error.set('Indica el motivo.');
        return this.exception(
          this.api.exceptionalRefund(id, { monto: this.xAmount, metodo: this.xMethod, motivo: this.reason.trim() }),
          'Devolución registrada. Si ese monto ya estaba facturado, emite la nota de crédito en Facturación.',
        );
      case 'guest': {
        const error = nameError(this.guest.nombreCompleto, 'el nombre del huésped', 120) ?? identificationError(this.guest.tipoIdentificacion, this.guest.identificacion, true);
        if (error) return this.error.set(error);
        const data: GuestData = {
          ...this.guest,
          nombreCompleto: cleanText(this.guest.nombreCompleto),
          identificacion: normalizeId(this.guest.identificacion) || null,
          tipoIdentificacion: this.guest.identificacion?.trim() ? this.guest.tipoIdentificacion : null,
        };
        const line = a.line.idReservaHabitacion;
        await this.run(async () => {
          if (a.guest)
            await firstValueFrom(this.api.updateGuest(id, line, a.guest.idHuesped, data));
          else await firstValueFrom(this.api.addGuest(id, line, data));
          await this.afterChange(a.guest ? 'Huésped actualizado.' : 'Huésped agregado.');
        });
        return;
      }
    }
  }

  private async apply(request: Observable<ReservationDetail>, message: string): Promise<void> {
    await this.run(async () => {
      this.reservation.set(await firstValueFrom(request));
      this.done(message);
    });
  }

  // PENDIENTE: espera al Jefe General. APROBADA: la registró el Jefe y ya se aplicó
  private async exception(request: Observable<ExceptionResult>, applied: string): Promise<void> {
    await this.run(async () => {
      const result = await firstValueFrom(request);
      if (result.estado === 'PENDIENTE') {
        announceApproval(result.idSolicitud);
        this.action.set(null);
        this.notice.set(`Quedó pendiente del Jefe General (${result.codigoSolicitud}).`);
      } else await this.afterChange(result.resultadoEjecucion || applied);
    });
  }

  private async afterChange(message: string): Promise<void> {
    this.reservation.set(await firstValueFrom(this.api.get(this.reservationId())));
    this.done(message);
  }

  private done(message: string): void {
    this.action.set(null);
    this.notice.set(message);
    this.changed.emit();
  }

  private open(action: Action): void {
    this.notice.set('');
    this.error.set('');
    this.action.set(action);
  }

  private async run(work: () => Promise<void>, lock = true): Promise<void> {
    if (this.busy()) return;
    this.busy.set(true);
    if (lock) this.busyChange.emit(true);
    this.error.set('');
    try {
      await work();
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.busy.set(false);
      if (lock) this.busyChange.emit(false);
    }
  }

  private emptyGuest(): GuestData {
    return { nombreCompleto: '', tipoIdentificacion: 'CEDULA', identificacion: '', esMenor: false };
  }
}
