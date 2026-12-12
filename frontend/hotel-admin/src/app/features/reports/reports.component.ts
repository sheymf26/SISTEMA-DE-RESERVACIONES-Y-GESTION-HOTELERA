import { dateRangeError, integerError } from '../../shared/validation';
import { DatePipe, formatDate } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  LOCALE_ID,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiAction } from '../../shared/action';
import { ChartPoint, ColumnChartComponent } from '../../shared/column-chart/column-chart.component';
import { CrcPipe, addDays, isoDate, today } from '../../shared/format';
import {
  FrequentClientRow,
  IncomeRow,
  OccupancyRow,
  ProductRow,
  ReportRange,
  ReportsApiService,
} from './reports-api.service';

type Tab = 'income' | 'occupancy' | 'clients' | 'products';
const crc = new CrcPipe();

// Reportes gerenciales (solo lectura, rango máximo de un año)
@Component({
  selector: 'app-reports',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, ColumnChartComponent],
  templateUrl: './reports.component.html',
  styleUrl: './reports.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReportsComponent implements OnInit {
  private readonly api = inject(ReportsApiService);
  private readonly locale = inject(LOCALE_ID);
  readonly action = new ApiAction();
  readonly tab = signal<Tab>('income');
  readonly income = signal<IncomeRow[]>([]);
  readonly occupancy = signal<OccupancyRow[]>([]);
  readonly clients = signal<FrequentClientRow[]>([]);
  readonly products = signal<ProductRow[]>([]);
  readonly money = (v: number) => crc.transform(v);
  readonly percent = (v: number) => `${v.toLocaleString('es-CR', { maximumFractionDigits: 1 })} %`;
  range: ReportRange = {
    desde: isoDate(new Date(new Date().getFullYear(), new Date().getMonth(), 1)),
    hasta: today(),
    agrupacion: 'DIA',
    top: 20,
  };

  readonly incomeTotal = computed(() => this.income().reduce((n, r) => n + r.total, 0));
  readonly incomePoints = computed<ChartPoint[]>(() =>
    this.income().map((r) => ({ label: this.period(r.periodo), value: r.total })),
  );
  readonly occupancyAverage = computed(() => {
    const rows = this.occupancy();
    return rows.length ? rows.reduce((n, r) => n + r.porcentajeOcupacion, 0) / rows.length : 0;
  });
  readonly occupancyPoints = computed<ChartPoint[]>(() =>
    this.occupancy().map((r) => ({ label: formatDate(r.fecha, 'dd/MM', this.locale), value: r.porcentajeOcupacion })),
  );
  readonly productPoints = computed<ChartPoint[]>(() =>
    this.products().slice(0, 10).map((r) => ({ label: r.producto, value: r.cantidad })),
  );

  ngOnInit(): void {
    void this.load();
  }

  setTab(tab: Tab): void {
    this.tab.set(tab);
    void this.load();
  }

  preset(days: number): void {
    this.range = { ...this.range, desde: addDays(today(), -days + 1), hasta: today() };
    void this.load();
  }

  async load(): Promise<void> {
    const r = this.range;
    const error = dateRangeError(r.desde, r.hasta, true) ?? integerError(r.top, 'Cantidad de resultados', 1, 100);
    if (error) return this.action.fail(error);
    if (addDays(r.desde, 366) <= r.hasta) return this.action.fail('El rango máximo es de un año.');
    await this.action.run(async () => {
      switch (this.tab()) {
        case 'income':
          this.income.set(await firstValueFrom(this.api.income(r)));
          break;
        case 'occupancy':
          this.occupancy.set(await firstValueFrom(this.api.occupancy(r)));
          break;
        case 'clients':
          this.clients.set(await firstValueFrom(this.api.frequentClients(r)));
          break;
        case 'products':
          this.products.set(await firstValueFrom(this.api.topProducts(r)));
          break;
      }
    });
  }

  period(value: string): string {
    return formatDate(value, this.range.agrupacion === 'MES' ? 'MMM yyyy' : 'dd/MM', this.locale);
  }
}
