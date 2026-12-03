import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiAction } from '../../shared/action';
import { CrcPipe } from '../../shared/format';
import { PagerComponent } from '../../shared/pager/pager.component';
import {
  RESERVATION_STATUS_LABELS,
  ReservationSummary,
} from '../reservations/models/reservation-api';
import { ReservationsApiService } from '../reservations/reservations-api.service';
import { StayActionsComponent } from './stay-actions/stay-actions.component';

const SIZE = 15;

// Búsqueda rápida de reservaciones para registrar llegadas y salidas
@Component({
  selector: 'app-check-in-out',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, PagerComponent, StayActionsComponent],
  templateUrl: './check-in-out.component.html',
  styleUrl: './check-in-out.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class CheckInOutComponent implements OnInit {
  private readonly api = inject(ReservationsApiService);
  readonly action = new ApiAction();
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly size = SIZE;
  readonly items = signal<ReservationSummary[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly mode = signal<'CONFIRMADA' | 'CHECKIN'>('CONFIRMADA');
  text = '';

  ngOnInit(): void {
    void this.load();
  }

  setMode(mode: 'CONFIRMADA' | 'CHECKIN'): void {
    this.mode.set(mode);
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
      const response = await firstValueFrom(
        this.api.list(
          { estado: this.mode(), desde: '', hasta: '', texto: this.text },
          this.page(),
          SIZE,
        ),
      );
      this.items.set(response.items);
      this.total.set(response.total);
    });
  }
}
