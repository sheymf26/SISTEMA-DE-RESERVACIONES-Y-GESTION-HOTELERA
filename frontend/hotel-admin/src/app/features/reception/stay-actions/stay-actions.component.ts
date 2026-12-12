import { DatePipe } from '@angular/common';
import { FormsModule } from '@angular/forms';
import {
  ChangeDetectionStrategy,
  Component,
  computed,
  inject,
  input,
  output,
  signal,
} from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../../shared/action';
import { DialogComponent } from '../../../shared/dialog/dialog.component';
import { CrcPipe } from '../../../shared/format';
import { ReservationLine } from '../../reservations/models/reservation-api';
import { ReservationDetail } from '../../reservations/models/reservation-api';
import type { OperationalState } from '../operational-status.component';
import { ReservationDetailComponent } from '../../reservations/reservation-detail/reservation-detail.component';
import { ReservationsApiService } from '../../reservations/reservations-api.service';
import {
  CheckOutResult,
  IssuedCard,
  ReceptionApiService,
  RoomCard,
} from '../reception-api.service';

// Reservación mínima sobre la que actúa recepción
export interface StayRef {
  idReserva: number;
  codigoReserva: string;
  estado: string;
  operacion?: OperationalState | null;
}

type Dialog = 'checkin' | 'checkout' | 'cards' | 'detail' | 'no-show' | null;

// Botones de check-in, check-out, tarjetas de acceso y detalle de una reservación
@Component({
  selector: 'app-stay-actions',
  standalone: true,
  imports: [DialogComponent, ReservationDetailComponent, CrcPipe, DatePipe, FormsModule],
  templateUrl: './stay-actions.component.html',
  styleUrl: './stay-actions.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class StayActionsComponent {
  private readonly api = inject(ReceptionApiService);
  private readonly reservations = inject(ReservationsApiService);
  readonly session = inject(ApiSessionService);
  readonly stay = input.required<StayRef>();
  readonly changed = output<void>();
  readonly interaction = output<boolean>();
  readonly absence = signal<ReservationDetail | null>(null);
  noShowReason = '';
  readonly dialog = signal<Dialog>(null);
  readonly action = new ApiAction();
  readonly result = signal<CheckOutResult | null>(null);
  readonly cards = signal<RoomCard[]>([]);
  readonly lines = signal<ReservationLine[]>([]);
  readonly issued = signal<IssuedCard | null>(null);
  readonly detailBusy = signal(false);
  readonly humanize = humanize;
  readonly tone = tone;
  private dirty = false;

  readonly canOperate = computed(() => this.session.can('puedeEditar', 'RECEPCION'));
  readonly canIssue = computed(() => this.session.can('puedeCrear', 'RECEPCION'));
  readonly canSeeReservation = computed(() => this.session.can('puedeVer', 'RESERVAS'));

  open(dialog: Dialog): void {
    this.action.reset();
    this.result.set(null);
    this.issued.set(null);
    this.dialog.set(dialog);
    this.interaction.emit(dialog !== null);
    if (dialog === 'no-show') { this.absence.set(null); this.noShowReason = ''; void this.refreshNoShow(); }
    if (dialog === 'cards') void this.loadCards();
  }

  close(): void {
    this.dialog.set(null);
    this.interaction.emit(false);
    if (this.dirty) {
      this.dirty = false;
      this.changed.emit();
    }
  }

  async checkIn(): Promise<void> {
    const ok = await this.action.run(
      () => firstValueFrom(this.api.checkIn(this.stay().idReserva)),
      'Check-in registrado. Las habitaciones quedaron ocupadas.',
    );
    if (ok) this.dirty = true;
  }

  async checkOut(): Promise<void> {
    const ok = await this.action.run(async () =>
      this.result.set(await firstValueFrom(this.api.checkOut(this.stay().idReserva))),
    );
    if (ok) this.dirty = true;
  }
  async noShow(): Promise<void> {
    if (this.noShowReason.trim().length < 10) { this.action.fail('Describa la comprobación de la ausencia (al menos 10 caracteres).'); return; }
    const reviewed = this.absence(); const percentage = reviewed?.operacion?.porcentajeNoShow;
    if (!reviewed?.operacion || percentage == null) { this.action.fail('Actualice el resumen de ausencia antes de confirmar.'); return; }
    const ok = await this.action.run(async () => { await firstValueFrom(this.api.noShow(this.stay().idReserva, this.noShowReason.trim(), reviewed.montoPagado, percentage)); }, 'Ausencia confirmada. Las habitaciones fueron liberadas; no se transfirió dinero.');
    if (ok) this.dirty = true;
  }
  async refreshNoShow(): Promise<void> { await this.action.run(async () => this.absence.set(await firstValueFrom(this.reservations.get(this.stay().idReserva)))); }

  async loadCards(): Promise<void> {
    const id = this.stay().idReserva;
    await this.action.run(async () => {
      const [cards, detail] = await Promise.all([
        firstValueFrom(this.api.cards(id)),
        firstValueFrom(this.reservations.get(id)),
      ]);
      this.cards.set(cards);
      this.lines.set(detail.habitaciones.filter((l) => l.estado !== 'CANCELADA'));
    });
  }

  cardsOf(line: ReservationLine): RoomCard[] {
    return this.cards().filter((c) => c.idReservaHabitacion === line.idReservaHabitacion);
  }

  async issue(line: ReservationLine): Promise<void> {
    const id = this.stay().idReserva;
    let card: IssuedCard | null = null;
    const ok = await this.action.run(async () => {
      card = await firstValueFrom(this.api.issueCard(id, line.idReservaHabitacion));
      this.cards.set(await firstValueFrom(this.api.cards(id)));
    }, `Tarjeta emitida para ${line.habitacion}.`);
    if (ok) this.issued.set(card);
  }

  async revoke(card: RoomCard): Promise<void> {
    if (!confirm(`¿Revocar la tarjeta ${card.codigoTarjeta}? Dejará de abrir la puerta.`)) return;
    await this.action.run(async () => {
      await firstValueFrom(this.api.revokeCard(card.idTarjeta));
      this.cards.set(await firstValueFrom(this.api.cards(this.stay().idReserva)));
    }, 'Tarjeta revocada.');
  }

  async copy(text: string): Promise<void> {
    try {
      await navigator.clipboard.writeText(text);
      this.action.notice.set('Código copiado al portapapeles.');
    } catch {
      this.action.fail('No se pudo copiar; selecciona el texto y cópialo manualmente.');
    }
  }

  reservationChanged(): void {
    this.dirty = true;
  }
}
