import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  OnDestroy,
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
import { OperationalStatusComponent } from './operational-status.component';
import { watchOperationalChanges } from './operational-refresh';
import { apiError } from '../../core/session/api-session.service';

// Panel del día: llegadas, salidas y huéspedes hospedados
@Component({
  selector: 'app-reception',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, StayActionsComponent, OperationalStatusComponent],
  templateUrl: './reception.component.html',
  styleUrl: './reception.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReceptionComponent implements OnInit, OnDestroy {
  private readonly api = inject(ReceptionApiService);
  readonly action = new ApiAction();
  readonly panel = signal<ReceptionPanel | null>(null);
  readonly isToday = computed(() => this.date() === this.todayValue());
  readonly todayValue = signal(today());
  readonly date = signal(today());
  readonly humanize = humanize;
  readonly tone = tone;
  readonly interacting = signal(false);
  private request = 0;
  private disposed = false;
  private followToday = true;
  constructor() { watchOperationalChanges(() => void this.load(), () => this.interacting()); }
  ngOnDestroy() { this.disposed = true; this.request++; }
  readonly columns = computed(() => {
    const p = this.panel();
    if (!p) return [];
    return [
      { key: 'llegadas', title: 'Llegadas', hint: 'Agenda del día y llegadas anteriores sin atender cuando se consulta hoy', items: p.llegadas },
      { key: 'salidas', title: 'Salidas', hint: 'Salen este día o ya debieron salir', items: p.salidas },
      { key: 'hospedados', title: 'Hospedados', hint: 'Estado actual: solo estadías con check-in real', items: p.hospedados },
    ];
  });

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    const request = ++this.request; const date = this.followToday ? undefined : this.date();
    this.action.busy.set(true); this.action.error.set('');
    try { const p = await firstValueFrom(this.api.panel(date)); if (request === this.request && !this.disposed) {
      this.panel.set(p);
      if (this.followToday) { this.date.set(p.fecha); this.todayValue.set(p.fecha); }
    } }
    catch (e) { if (request === this.request && !this.disposed) this.action.fail(apiError(e)); }
    finally { if (request === this.request && !this.disposed) this.action.busy.set(false); }
  }

  move(days: number): void {
    this.followToday = false;
    this.date.set(addDays(this.date(), days));
    void this.load();
  }

  pick(value: string): void {
    if (!value) return;
    this.followToday = value === this.todayValue();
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
