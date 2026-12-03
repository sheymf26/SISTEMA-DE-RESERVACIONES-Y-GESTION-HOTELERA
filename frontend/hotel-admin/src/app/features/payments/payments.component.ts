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
import { ApiAction } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe } from '../../shared/format';
import { PagerComponent } from '../../shared/pager/pager.component';
import {
  RESERVATION_STATUS_LABELS,
  ReservationStatus,
  ReservationSummary,
} from '../reservations/models/reservation-api';
import { ReservationDetailComponent } from '../reservations/reservation-detail/reservation-detail.component';
import { ReservationsApiService } from '../reservations/reservations-api.service';

const SIZE = 20;
const TABS: { status: ReservationStatus; label: string }[] = [
  { status: 'PENDIENTE', label: 'Anticipos pendientes' },
  { status: 'CONFIRMADA', label: 'Confirmadas con saldo' },
  { status: 'CHECKIN', label: 'Hospedados con saldo' },
];

// Cobros: reservaciones con saldo; los pagos se registran y anulan en el detalle de cada una
@Component({
  selector: 'app-payments',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, PagerComponent, DialogComponent, ReservationDetailComponent],
  templateUrl: './payments.component.html',
  styleUrl: './payments.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PaymentsComponent implements OnInit {
  private readonly api = inject(ReservationsApiService);
  readonly action = new ApiAction();
  readonly tabs = TABS;
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly size = SIZE;
  readonly status = signal<ReservationStatus>('PENDIENTE');
  readonly items = signal<ReservationSummary[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly selected = signal<number | null>(null);
  readonly detailBusy = signal(false);
  readonly withBalance = computed(() => this.items().filter((r) => r.saldoTotal > 0));
  readonly pending = computed(() => this.withBalance().reduce((n, r) => n + r.saldoTotal, 0));
  text = '';
  private dirty = false;

  ngOnInit(): void {
    void this.load();
  }

  setStatus(status: ReservationStatus): void {
    this.status.set(status);
    this.page.set(1);
    void this.load();
  }

  search(): void {
    this.page.set(1);
    void this.load();
  }

  paginate(page: number): void {
    this.page.set(page);
    void this.load();
  }

  async load(): Promise<void> {
    await this.action.run(async () => {
      const page = await firstValueFrom(
        this.api.list({ estado: this.status(), desde: '', hasta: '', texto: this.text }, this.page(), SIZE),
      );
      this.items.set(page.items);
      this.total.set(page.total);
    });
  }

  close(): void {
    this.selected.set(null);
    if (this.dirty) {
      this.dirty = false;
      void this.load();
    }
  }

  changed(): void {
    this.dirty = true;
  }
}
