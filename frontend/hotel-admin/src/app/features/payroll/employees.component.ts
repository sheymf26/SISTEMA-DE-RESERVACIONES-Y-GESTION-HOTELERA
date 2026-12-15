import { IdInputDirective } from '../../shared/input-limits.directive';
import { PhoneFieldComponent } from '../../shared/phone-field.component';
import { integerError, textError, validDate } from '../../shared/validation';
import { positiveMoneyError } from '../../shared/money';
import { contactError, identificationError, normalizeContact, normalizeId } from '../../shared/validation';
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
import { CrcPipe, today } from '../../shared/format';
import { formatIban, isValidCostaRicaIban, normalizeIban } from '../../shared/iban';
import { PagerComponent } from '../../shared/pager/pager.component';
import { ID_TYPES } from '../reservations/models/reservation-api';
import {
  Employee,
  EmployeeSummary,
  JobData,
  PayrollApiService,
  PersonData,
  Position,
} from './payroll-api.service';

const SIZE = 20;

// Empleados del hotel (datos personales y laborales, bajas) y catálogo de puestos
@Component({
  selector: 'app-employees',
  standalone: true,
  imports: [IdInputDirective, PhoneFieldComponent, FormsModule, DatePipe, CrcPipe, PagerComponent, DialogComponent],
  templateUrl: './employees.component.html',
  styleUrl: './employees.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class EmployeesComponent implements OnInit {
  private readonly api = inject(PayrollApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly idTypes = ID_TYPES;
  readonly size = SIZE;
  readonly tab = signal<'employees' | 'positions'>('employees');
  readonly employees = signal<EmployeeSummary[]>([]);
  readonly positions = signal<Position[]>([]);
  readonly activePositions = computed(() => this.positions().filter((p) => p.activo));
  readonly total = signal(0);
  readonly page = signal(1);
  readonly creating = signal(false);
  readonly selected = signal<Employee | null>(null);
  readonly position = signal<Position | 'new' | null>(null);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'PLANILLA'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'PLANILLA'));
  readonly canDismiss = computed(() => this.session.can('puedeAnular', 'PLANILLA'));
  filters = { texto: '', idPuesto: null as number | null, activo: true as boolean | null };
  person: PersonData = this.emptyPerson();
  job: JobData & { fechaIngreso: string } = this.emptyJob();
  exitDate = today();
  positionName = '';
  positionActive = true;
  salaryReason = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [page, positions] = await Promise.all([
        firstValueFrom(this.api.employees(this.filters, this.page(), SIZE)),
        firstValueFrom(this.api.positions()),
      ]);
      this.employees.set(page.items);
      this.total.set(page.total);
      this.positions.set(positions);
    });
  }

  search(): void {
    this.page.set(1);
    void this.load();
  }

  paginate(page: number): void {
    this.page.set(page);
    void this.load();
  }

  create(): void {
    this.person = this.emptyPerson();
    this.job = { ...this.emptyJob(), idPuesto: this.activePositions()[0]?.idPuesto ?? 0 };
    this.form.reset();
    this.creating.set(true);
  }

  async register(): Promise<void> {
    const p = normalizeContact(this.person);
    const error = contactError(p) ?? identificationError(p.tipoIdentificacion, p.identificacion);
    if (error) return this.form.fail(error);
    this.person = normalizeContact({ ...p, identificacion: normalizeId(p.identificacion) });
    const jobError = integerError(this.job.idPuesto, 'Puesto', 1, 2147483647) ?? positiveMoneyError(this.job.montoSalario) ?? salaryCapError(this.job.montoSalario);
    if (jobError) return this.form.fail(jobError);
    const reasonError = textError(this.salaryReason, 'el motivo del cambio', 500, false);
    if (reasonError) return this.form.fail(reasonError);
    const iban = this.iban(this.job.cuentaIBAN);
    if (iban && !isValidCostaRicaIban(iban)) return this.form.fail('El IBAN debe ser CR seguido de 20 dígitos.');
    if (!validDate(this.job.fechaIngreso)) return this.form.fail('Indica una fecha de ingreso válida.');
    const ok = await this.form.run(async () => {
      const employee = await firstValueFrom(
        this.api.registerEmployee({ ...p, identificacion: normalizeId(p.identificacion) }, { ...this.job, cuentaIBAN: iban }),
      );
      this.creating.set(false);
      this.selected.set(employee);
    });
    if (ok) void this.load();
  }

  async open(item: EmployeeSummary): Promise<void> {
    this.form.reset();
    await this.list.run(async () => {
      const e = await firstValueFrom(this.api.employee(item.idEmpleado));
      this.fill(e);
      this.selected.set(e);
    });
  }

  async saveJob(): Promise<void> {
    const e = this.selected();
    if (!e) return;
    const jobError = integerError(this.job.idPuesto, 'Puesto', 1, 2147483647) ?? positiveMoneyError(this.job.montoSalario) ?? salaryCapError(this.job.montoSalario);
    if (jobError) return this.form.fail(jobError);
    const reasonError = textError(this.salaryReason, 'el motivo del cambio', 500, false);
    if (reasonError) return this.form.fail(reasonError);
    const iban = this.iban(this.job.cuentaIBAN);
    if (iban && !isValidCostaRicaIban(iban)) return this.form.fail('El IBAN debe ser CR seguido de 20 dígitos.');
    const job: JobData = {
      idPuesto: this.job.idPuesto,
      tipoSalario: this.job.tipoSalario,
      montoSalario: this.job.montoSalario,
      cuentaIBAN: iban,
      motivoCambio: this.salaryChanged() ? this.salaryReason.trim() || null : null,
    };
    const ok = await this.form.run(async () => {
      const updated = await firstValueFrom(this.api.updateJob(e.idEmpleado, job));
      this.fill(updated);
      this.selected.set(updated);
    }, 'Datos laborales actualizados.');
    // Si el salario quedó pendiente del Jefe General, lo demás sí se guardó: se recarga el empleado
    if (ok && this.selected()?.montoSalario !== job.montoSalario) {
      const notice = this.form.notice();
      const updated = await firstValueFrom(this.api.employee(e.idEmpleado)).catch(() => null);
      if (updated) {
        this.fill(updated);
        this.selected.set(updated);
      }
      this.form.notice.set(notice);
    }
    if (ok) void this.load();
  }

  // Cualquier cambio de salario de alguien que no es el Jefe General pasa por aprobación
  salaryChanged(): boolean {
    const e = this.selected();
    return !!e && (Number(this.job.montoSalario) !== e.montoSalario || this.job.tipoSalario !== e.tipoSalario);
  }

  async saveContact(): Promise<void> {
    const e = this.selected();
    const p = normalizeContact(this.person);
    if (!e) return;
    const error = contactError(p);
    if (error) return this.form.fail(error);
    this.person = normalizeContact(p);
    await this.form.run(async () => {
      const updated = await firstValueFrom(
        this.api.updateContact(e.idEmpleado, {
          nombre: p.nombre.trim(),
          apellidos: p.apellidos.trim(),
          correo: p.correo.trim(),
          telefono: p.telefono?.trim() || null,
        }),
      );
      this.fill(updated);
      this.selected.set(updated);
      void this.load();
    }, 'Datos de contacto actualizados.');
  }

  async dismiss(): Promise<void> {
    const e = this.selected();
    if (!e || !confirm(`¿Dar de baja a ${e.nombre} ${e.apellidos}? Se le quitarán los roles del sistema y se cerrarán sus sesiones.`)) return;
    await this.form.run(async () => {
      await firstValueFrom(this.api.dismiss(e.idEmpleado, this.exitDate));
      this.selected.set(await firstValueFrom(this.api.employee(e.idEmpleado)));
      void this.load();
    }, 'Empleado dado de baja.');
  }

  async reactivate(): Promise<void> {
    const e = this.selected();
    if (!e) return;
    await this.form.run(async () => {
      await firstValueFrom(this.api.reactivate(e.idEmpleado));
      this.selected.set(await firstValueFrom(this.api.employee(e.idEmpleado)));
      void this.load();
    }, 'Empleado reactivado. Si necesita acceso al sistema, asígnale un rol en Usuarios y permisos.');
  }

  editPosition(position: Position | 'new'): void {
    this.positionName = position === 'new' ? '' : position.nombre;
    this.positionActive = position === 'new' ? true : position.activo;
    this.form.reset();
    this.position.set(position);
  }

  async savePosition(): Promise<void> {
    const current = this.position();
    const nombre = this.positionName.trim();
    if (!current) return;
    const error = textError(nombre, 'el nombre del puesto', 60);
    if (error) return this.form.fail(error);
    const ok = await this.form.run(() =>
      current === 'new'
        ? firstValueFrom(this.api.createPosition({ nombre, idRol: null, activo: this.positionActive }))
        : firstValueFrom(this.api.updatePosition(current.idPuesto, { nombre, idRol: current.idRol, activo: this.positionActive })),
    );
    if (ok) {
      this.position.set(null);
      void this.load();
    }
  }

  // El IBAN se acepta con espacios; la API guarda los 22 caracteres sin ellos
  private iban(value: string | null): string | null {
    return normalizeIban(value);
  }

  formatIbanInput(): void {
    this.job.cuentaIBAN = formatIban(this.job.cuentaIBAN);
  }

  private fill(e: Employee): void {
    this.salaryReason = '';
    this.person = {
      tipoIdentificacion: e.tipoIdentificacion,
      identificacion: e.identificacion,
      nombre: e.nombre,
      apellidos: e.apellidos,
      correo: e.correo,
      telefono: e.telefono ?? '',
    };
    this.job = {
      idPuesto: e.idPuesto,
      tipoSalario: e.tipoSalario,
      montoSalario: e.montoSalario,
      cuentaIBAN: e.cuentaIBAN ?? '',
      fechaIngreso: e.fechaIngreso,
    };
    this.exitDate = today();
  }

  private emptyPerson(): PersonData {
    return { tipoIdentificacion: 'CEDULA', identificacion: '', nombre: '', apellidos: '', correo: '', telefono: '' };
  }

  private emptyJob(): JobData & { fechaIngreso: string } {
    return { idPuesto: 0, tipoSalario: 'MENSUAL', montoSalario: 0, cuentaIBAN: '', fechaIngreso: today() };
  }
}

// Tope para no aceptar salarios absurdos (la API valida lo mismo)
const MAX_SALARY = 100_000_000;
function salaryCapError(value: number): string | null {
  return Number(value) > MAX_SALARY ? 'El salario no puede superar ₡100 000 000.' : null;
}
