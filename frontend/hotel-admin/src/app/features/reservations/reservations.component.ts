import { CurrencyPipe, DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnDestroy,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { IonModal } from '@ionic/angular';
import { Subscription } from 'rxjs';
import { OperationalStatusComponent } from '../reception/operational-status.component';
import { watchOperationalChanges } from '../reception/operational-refresh';
import {
  ApiSessionService,
  apiError,
} from '../../core/session/api-session.service';
import { IconComponent } from '../../shared/icon/icon.component';
import {
  EMPTY_RESERVATION_FILTERS,
  RESERVATION_STATUSES,
  RESERVATION_STATUS_LABELS,
  ReservationDetail,
  ReservationFilters,
  ReservationSummary,
} from './models/reservation-api';
import { ReservationCreateComponent } from './reservation-create/reservation-create.component';
import { ReservationDetailComponent } from './reservation-detail/reservation-detail.component';
import {
  RESERVATIONS_PAGE_SIZE,
  ReservationsApiService,
} from './reservations-api.service';

@Component({
  selector: 'app-reservations',
  standalone: true,
  imports: [
    FormsModule,
    CurrencyPipe,
    DatePipe,
    IonModal,
    IconComponent,
    ReservationCreateComponent,
    ReservationDetailComponent,
    OperationalStatusComponent,
  ],
  templateUrl: './reservations.component.html',
  styleUrl: './reservations.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservationsComponent implements OnInit, OnDestroy {
  private readonly api = inject(ReservationsApiService);
  private readonly route = inject(ActivatedRoute);
  readonly session = inject(ApiSessionService);
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly statuses = RESERVATION_STATUSES;
  filters: ReservationFilters = { ...EMPTY_RESERVATION_FILTERS };
  readonly items = signal<ReservationSummary[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly loading = signal(false);
  readonly error = signal('');
  readonly notice = signal('');
  readonly mode = signal<'create' | 'detail' | null>(null);
  readonly selectedId = signal<number | null>(null);
  readonly busy = signal(false);
  readonly pages = computed(() =>
    Math.max(1, Math.ceil(this.total() / RESERVATIONS_PAGE_SIZE)),
  );
  readonly canCreate = computed(
    () => this.session.can('puedeCrear', 'RESERVAS'),
  );
  private request?: Subscription;
  private dirty = false;
  constructor() { watchOperationalChanges(() => this.load(), () => this.mode() !== null || this.loading()); }

  ngOnInit(): void {
    this.load();
    // ?id= abre el detalle (p. ej. la reservación creada desde una cotización, para cobrar el anticipo)
    const id = Number(this.route.snapshot.queryParamMap.get('id'));
    if (id > 0) {
      if (this.route.snapshot.queryParamMap.get('origen') === 'cotizacion')
        this.notice.set('Reservación creada desde la cotización. Registra el anticipo antes de que expire.');
      this.selectedId.set(id);
      this.mode.set('detail');
    }
  }

  ngOnDestroy(): void {
    this.request?.unsubscribe();
  }

  load(): void {
    this.request?.unsubscribe();
    this.loading.set(true);
    this.error.set('');
    this.request = this.api.list(this.filters, this.page()).subscribe({
      next: (response) => {
        this.items.set(response.items);
        this.total.set(response.total);
        this.loading.set(false);
      },
      error: (error) => {
        this.items.set([]);
        this.loading.set(false);
        this.error.set(apiError(error));
      },
    });
  }

  search(): void {
    if (this.filters.desde && this.filters.hasta && this.filters.hasta < this.filters.desde) {
      this.error.set('La fecha "hasta" no puede ser anterior a "desde".');
      return;
    }
    this.page.set(1);
    this.load();
  }

  clear(): void {
    this.filters = { ...EMPTY_RESERVATION_FILTERS };
    this.search();
  }

  paginate(delta: number): void {
    this.page.update((p) => p + delta);
    this.load();
  }

  create(): void {
    this.notice.set('');
    this.selectedId.set(null);
    this.mode.set('create');
  }

  open(item: ReservationSummary): void {
    this.notice.set('');
    this.selectedId.set(item.idReserva);
    this.mode.set('detail');
  }

  // Tras crear se abre el detalle para registrar el anticipo de una vez
  created(reservation: ReservationDetail): void {
    this.dirty = true;
    this.notice.set(
      `Se creó la reservación ${reservation.codigoReserva}. Registra el anticipo antes de que expire.`,
    );
    this.selectedId.set(reservation.idReserva);
    this.mode.set('detail');
  }

  changed(): void {
    this.dirty = true;
  }

  close(): void {
    this.mode.set(null);
    this.busy.set(false);
    if (this.dirty) {
      this.dirty = false;
      this.load();
    }
  }
}
