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
import { ApiAction, humanize, tone } from '../../shared/action';
import { CrcPipe, addDays, today } from '../../shared/format';
import { RESERVATION_STATUS_LABELS, ReservationStatus } from '../reservations/models/reservation-api';
import { ReceptionApiService, ReceptionPanel, Stay } from './reception-api.service';
import { StayActionsComponent } from './stay-actions/stay-actions.component';

// Panel del día: llegadas, salidas y huéspedes hospedados
@Component({
  selector: 'app-reception',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, StayActionsComponent],
  templateUrl: './reception.component.html',
  styleUrl: './reception.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReceptionComponent implements OnInit {
  private readonly api = inject(ReceptionApiService);
  readonly action = new ApiAction();
  readonly panel = signal<ReceptionPanel | null>(null);
  readonly isToday = computed(() => this.date() === today());
  readonly todayValue = today();
  readonly date = signal(today());
  readonly humanize = humanize;
  readonly tone = tone;
  readonly columns = computed(() => {
    const p = this.panel();
    if (!p) return [];
    return [
      { key: 'llegadas', title: 'Llegadas', hint: 'Entran este día', items: p.llegadas },
      { key: 'salidas', title: 'Salidas', hint: 'Salen este día o ya debieron salir', items: p.salidas },
      { key: 'hospedados', title: 'Hospedados', hint: 'Estadías en curso', items: p.hospedados },
    ];
  });

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.action.run(async () =>
      this.panel.set(await firstValueFrom(this.api.panel(this.date()))),
    );
  }

  move(days: number): void {
    this.date.set(addDays(this.date(), days));
    void this.load();
  }

  pick(value: string): void {
    if (!value) return;
    this.date.set(value);
    void this.load();
  }

  statusLabel(state: string): string {
    return RESERVATION_STATUS_LABELS[state as ReservationStatus] ?? humanize(state);
  }

  rooms(stay: Stay): string {
    return stay.habitaciones.map((h) => h.codigo).join(', ');
  }

  people(stay: Stay): number {
    return stay.habitaciones.reduce((n, h) => n + h.adultos + h.ninos, 0);
  }

  // Habitaciones que todavía no están listas para el check-in
  notReady(stay: Stay): string[] {
    return stay.habitaciones
      .filter((h) => h.estadoHabitacion !== 'DISPONIBLE')
      .map((h) => `${h.codigo} (${humanize(h.estadoHabitacion).toLowerCase()})`);
  }
}
