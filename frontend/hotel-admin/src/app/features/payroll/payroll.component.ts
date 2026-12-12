import { dateRangeError, validDate, integerError, decimalError } from '../../shared/validation';
import { nonNegativeMoneyError } from '../../shared/money';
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
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, addDays, today } from '../../shared/format';
import {
  EmployeeSummary,
  HoursRecord,
  Payroll,
  PayrollApiService,
  PayrollLine,
  PayrollSummary,
} from './payroll-api.service';

// Planillas (generar, ajustar, aprobar, pagar, anular) y registro de horas trabajadas
@Component({
  selector: 'app-payroll',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, DialogComponent],
  templateUrl: './payroll.component.html',
  styleUrl: './payroll.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PayrollComponent implements OnInit {
  private readonly api = inject(PayrollApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly humanize = humanize;
  readonly tone = tone;
  readonly tab = signal<'payrolls' | 'hours'>('payrolls');
  readonly payrolls = signal<PayrollSummary[]>([]);
  readonly payroll = signal<Payroll | null>(null);
  readonly generating = signal(false);
  readonly adjusting = signal<PayrollLine | null>(null);
  readonly hours = signal<HoursRecord[]>([]);
  readonly employees = signal<EmployeeSummary[]>([]);
  readonly chosen = signal<Set<number>>(new Set());
  readonly addingHours = signal(false);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'PLANILLA'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'PLANILLA'));
  readonly canApprove = computed(() => this.session.can('puedeAnular', 'PLANILLA'));
  readonly pendingHours = computed(() => this.hours().filter((h) => !h.aprobado));
  year: number | null = Number(today().slice(0, 4));
  status = '';
  period = { tipoPeriodo: 'QUINCENAL', fechaInicio: '', fechaFin: '', fechaPago: '' };
  adjust = { bonificaciones: 0, impuestoRenta: 0, otrasDeducciones: 0 };
  hoursFilter = { idEmpleado: null as number | null, desde: addDays(today(), -14), hasta: today(), aprobado: null as boolean | null };
  entry = { idEmpleado: null as number | null, fecha: today(), horasOrdinarias: 8, horasExtra: 0 };

  ngOnInit(): void {
    void this.loadPayrolls();
  }

  setTab(tab: 'payrolls' | 'hours'): void {
    this.tab.set(tab);
    this.list.reset();
    if (tab === 'hours') void this.loadHours();
    else void this.loadPayrolls();
  }

  async loadPayrolls(): Promise<void> {
    await this.list.run(async () =>
      this.payrolls.set(await firstValueFrom(this.api.payrolls({ estado: this.status, anio: this.year }))),
    );
  }

  async open(item: PayrollSummary): Promise<void> {
    this.form.reset();
    await this.list.run(async () => this.payroll.set(await firstValueFrom(this.api.payroll(item.idPlanilla))));
  }

  // Sugerencia: la quincena en curso (1–15 o 16–fin de mes)
  startGenerate(): void {
    const [y, month, day] = today().split('-').map(Number);
    const m = month - 1;
    const first = day <= 15;
    const iso = (d: Date) => d.toISOString().slice(0, 10);
    this.period = {
      tipoPeriodo: 'QUINCENAL',
      fechaInicio: iso(new Date(Date.UTC(y, m, first ? 1 : 16))),
      fechaFin: iso(new Date(Date.UTC(y, m, first ? 15 : new Date(y, m + 1, 0).getDate()))),
      fechaPago: iso(new Date(Date.UTC(y, m, first ? 15 : new Date(y, m + 1, 0).getDate()))),
    };
    this.form.reset();
    this.generating.set(true);
  }

  async generate(): Promise<void> {
    const p = this.period;
    const error = dateRangeError(p.fechaInicio, p.fechaFin, true);
    if (error) return this.form.fail(error);
    const payDateError = dateRangeError(p.fechaFin, p.fechaPago, true);
    if (payDateError) return this.form.fail('La fecha de pago debe ser igual o posterior al fin del periodo.');
    const ok = await this.form.run(async () => this.payroll.set(await firstValueFrom(this.api.generate(p))));
    if (ok) {
      this.generating.set(false);
      void this.loadPayrolls();
    }
  }

  startAdjust(line: PayrollLine): void {
    this.adjust = {
      bonificaciones: line.bonificaciones,
      impuestoRenta: line.impuestoRenta,
      otrasDeducciones: line.otrasDeducciones,
    };
    this.form.reset();
    this.adjusting.set(line);
  }

  async saveAdjust(): Promise<void> {
    const line = this.adjusting();
    const p = this.payroll();
    if (!line || !p) return;
    const a = this.adjust;
    const error = nonNegativeMoneyError(a.bonificaciones) ?? nonNegativeMoneyError(a.impuestoRenta) ?? nonNegativeMoneyError(a.otrasDeducciones);
    if (error) return this.form.fail(error);
    const ok = await this.form.run(async () =>
      this.payroll.set(await firstValueFrom(this.api.adjust(p.resumen.idPlanilla, line.idPlanillaDetalle, a))),
    );
    if (ok) {
      this.adjusting.set(null);
      void this.loadPayrolls();
    }
  }

  async transition(kind: 'approve' | 'pay' | 'cancel'): Promise<void> {
    const p = this.payroll();
    if (!p) return;
    const questions = {
      approve: '¿Aprobar la planilla? Después ya no se podrán ajustar las líneas.',
      pay: '¿Marcar la planilla como pagada?',
      cancel: '¿Anular la planilla? Esta acción no se puede deshacer.',
    };
    if (!confirm(questions[kind])) return;
    const id = p.resumen.idPlanilla;
    const request = kind === 'approve' ? this.api.approve(id) : kind === 'pay' ? this.api.pay(id) : this.api.cancel(id);
    const messages = { approve: 'Planilla aprobada.', pay: 'Planilla pagada.', cancel: 'Planilla anulada.' };
    const ok = await this.form.run(async () => this.payroll.set(await firstValueFrom(request)), messages[kind]);
    if (ok) void this.loadPayrolls();
  }

  async loadHours(): Promise<void> {
    await this.list.run(async () => {
      if (!this.employees().length) {
        const page = await firstValueFrom(this.api.employees({ texto: '', idPuesto: null, activo: true }, 1, 100));
        this.employees.set(page.items);
      }
      this.hours.set(await firstValueFrom(this.api.hours(this.hoursFilter)));
      this.chosen.set(new Set());
    });
  }

  toggle(id: number, checked: boolean): void {
    const next = new Set(this.chosen());
    if (checked) next.add(id);
    else next.delete(id);
    this.chosen.set(next);
  }

  toggleAll(checked: boolean): void {
    this.chosen.set(new Set(checked ? this.pendingHours().map((h) => h.idRegistro) : []));
  }

  async approveHours(): Promise<void> {
    const ids = [...this.chosen()];
    if (!ids.length) return;
    const ok = await this.list.run(() => firstValueFrom(this.api.approveHours(ids)), `${ids.length} registros aprobados.`);
    if (ok) {
      const notice = this.list.notice();
      await this.loadHours();
      this.list.notice.set(notice);
    }
  }

  startHours(record: HoursRecord | null): void {
    this.entry = record
      ? { idEmpleado: record.idEmpleado, fecha: record.fecha, horasOrdinarias: record.horasOrdinarias, horasExtra: record.horasExtra }
      : { idEmpleado: this.hoursFilter.idEmpleado, fecha: today(), horasOrdinarias: 8, horasExtra: 0 };
    this.form.reset();
    this.addingHours.set(true);
  }

  async saveHours(): Promise<void> {
    const e = this.entry;
    const error = integerError(e.idEmpleado, 'Empleado', 1, 2147483647) ?? decimalError(e.horasOrdinarias, 'Horas ordinarias', 0, 12) ?? decimalError(e.horasExtra, 'Horas extra', 0, 4);
    if (error) return this.form.fail(error);
    if (!validDate(e.fecha)) return this.form.fail('Indica una fecha válida.');
    const ok = await this.form.run(() =>
      firstValueFrom(this.api.saveHours({ ...e, idEmpleado: e.idEmpleado! })),
    );
    if (ok) {
      this.addingHours.set(false);
      void this.loadHours();
    }
  }
}
