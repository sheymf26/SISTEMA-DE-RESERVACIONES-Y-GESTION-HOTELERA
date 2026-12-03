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
import { ReservationsApiService } from '../reservations-api.service';

// Panel de acción abierto dentro del detalle (solo uno a la vez)
type Action =
  | { kind: 'pay' }
  | { kind: 'discount' }
  | { kind: 'cancel'; quote: CancellationQuote }
  | { kind: 'void'; payment: Payment }
  | { kind: 'occupancy'; line: ReservationLine }
  | { kind: 'change'; line: ReservationLine; rooms: AvailableRoom[] }
  | { kind: 'guest'; line: ReservationLine; guest: Guest | null };

@Component({
  selector: 'app-reservation-detail',
  standalone: true,
  imports: [FormsModule, CurrencyPipe, DatePipe],
  templateUrl: './reservation-detail.component.html',
  styleUrl: './reservation-detail.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservationDetailComponent implements OnInit {
  private readonly api = inject(ReservationsApiService);
  readonly session = inject(ApiSessionService);
  readonly reservationId = input.required<number>();
  readonly changed = output<void>();
  readonly busyChange = output<boolean>();
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly paymentLabels = PAYMENT_TYPE_LABELS;
  readonly methods = PAYMENT_METHODS;
  readonly payTypes: PaymentType[] = ['ANTICIPO', 'ABONO', 'PAGO_FINAL'];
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
  discountId: number | null = null;
  discountCode = '';
  adults = 1;
  children = 0;
  newRoom: number | null = null;
  guest: GuestData = this.emptyGuest();

  readonly editable = computed(() =>
    ['PENDIENTE', 'CONFIRMADA', 'CHECKIN'].includes(this.reservation()?.estado ?? ''),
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
    // Sugerencia: completar el anticipo si falta; si no, el saldo
    this.payType = r.saldoAnticipo > 0 ? 'ANTICIPO' : r.estado === 'CHECKIN' ? 'PAGO_FINAL' : 'ABONO';
    this.payAmount = r.saldoAnticipo > 0 ? r.saldoAnticipo : r.saldoTotal;
    this.payMethod = 'EFECTIVO';
    this.payReference = '';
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
    switch (a.kind) {
      case 'pay':
        if (!(this.payAmount > 0)) return this.error.set('Indica un monto mayor que cero.');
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
      case 'guest': {
        if (!this.guest.nombreCompleto.trim()) return this.error.set('Indica el nombre del huésped.');
        const data: GuestData = {
          ...this.guest,
          nombreCompleto: this.guest.nombreCompleto.trim(),
          identificacion: this.guest.identificacion?.trim() || null,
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
