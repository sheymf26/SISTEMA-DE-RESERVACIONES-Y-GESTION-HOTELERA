import { IdInputDirective } from '../../shared/input-limits.directive';
import { cleanText, nameError, identificationError, normalizeId } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { today } from '../../shared/format';
import {
  Guest,
  GuestData,
  ID_TYPES,
  RESERVATION_STATUS_LABELS,
  ReservationDetail,
  ReservationLine,
} from '../reservations/models/reservation-api';
import { ReservationsApiService } from '../reservations/reservations-api.service';

interface Editing {
  reservation: ReservationDetail;
  line: ReservationLine;
  guest: Guest | null;
}

// Huéspedes de las estadías en curso y de las llegadas del día
@Component({
  selector: 'app-guests',
  standalone: true,
  imports: [IdInputDirective, FormsModule, DatePipe, DialogComponent],
  templateUrl: './guests.component.html',
  styleUrl: './guests.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class GuestsComponent implements OnInit {
  private readonly reservations = inject(ReservationsApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly idTypes = ID_TYPES;
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly stays = signal<ReservationDetail[]>([]);
  readonly editing = signal<Editing | null>(null);
  readonly filter = signal('');
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'RESERVAS'));
  readonly visible = computed(() => {
    const text = this.filter().trim().toLowerCase();
    if (!text) return this.stays();
    return this.stays().filter(
      (r) =>
        r.codigoReserva.toLowerCase().includes(text) ||
        r.cliente.nombreCompleto.toLowerCase().includes(text) ||
        r.habitaciones.some(
          (l) =>
            l.habitacion.toLowerCase().includes(text) ||
            l.huespedes.some((g) => g.nombreCompleto.toLowerCase().includes(text)),
        ),
    );
  });
  readonly totalGuests = computed(() =>
    this.stays().reduce((n, r) => n + r.habitaciones.reduce((m, l) => m + l.huespedes.length, 0), 0),
  );
  draft: GuestData = this.empty();

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      // Mismo permiso del módulo (RESERVAS): hospedados y confirmadas que entran hoy
      const day = today();
      const [inHouse, arriving] = await Promise.all([
        firstValueFrom(this.reservations.list({ estado: 'CHECKIN', desde: '', hasta: '', texto: '' }, 1, 100)),
        firstValueFrom(this.reservations.list({ estado: 'CONFIRMADA', desde: day, hasta: day, texto: '' }, 1, 100)),
      ]);
      const ids = [
        ...inHouse.items.map((s) => s.idReserva),
        ...arriving.items.filter((s) => s.fechaEntrada === day).map((s) => s.idReserva),
      ];
      const unique = [...new Set(ids)];
      const details = await Promise.all(
        unique.map((id) => firstValueFrom(this.reservations.get(id))),
      );
      this.stays.set(details);
    });
  }

  // Huéspedes registrados frente a personas declaradas en la línea
  missing(line: ReservationLine): number {
    return Math.max(0, line.adultos + line.ninos - line.huespedes.length);
  }

  edit(reservation: ReservationDetail, line: ReservationLine, guest: Guest | null): void {
    this.draft = guest
      ? {
          nombreCompleto: guest.nombreCompleto,
          tipoIdentificacion: guest.tipoIdentificacion ?? 'CEDULA',
          identificacion: guest.identificacion ?? '',
          esMenor: guest.esMenor,
        }
      : this.empty();
    this.form.reset();
    this.editing.set({ reservation, line, guest });
  }

  async save(): Promise<void> {
    const e = this.editing();
    if (!e) return;
    const name = cleanText(this.draft.nombreCompleto);
    const error = nameError(name, 'el nombre del huésped', 120) ?? identificationError(this.draft.tipoIdentificacion, this.draft.identificacion, true);
    if (error) return this.form.fail(error);
    const id = normalizeId(this.draft.identificacion) || null;
    const data: GuestData = {
      nombreCompleto: name,
      identificacion: id,
      tipoIdentificacion: id ? this.draft.tipoIdentificacion : null,
      esMenor: this.draft.esMenor,
    };
    const r = e.reservation.idReserva;
    const line = e.line.idReservaHabitacion;
    const ok = await this.form.run(async () => {
      if (e.guest) await firstValueFrom(this.reservations.updateGuest(r, line, e.guest.idHuesped, data));
      else await firstValueFrom(this.reservations.addGuest(r, line, data));
      const fresh = await firstValueFrom(this.reservations.get(r));
      this.stays.update((list) => list.map((x) => (x.idReserva === r ? fresh : x)));
    });
    if (ok) this.editing.set(null);
  }

  private empty(): GuestData {
    return { nombreCompleto: '', tipoIdentificacion: 'CEDULA', identificacion: '', esMenor: false };
  }
}
