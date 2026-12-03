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
import { EmployeeSummary, PayrollApiService } from '../payroll/payroll-api.service';
import { Role, UserSummary, UsersApiService } from './users-api.service';

const USERNAME = /^[A-Za-z0-9._-]{4,50}$/;

// Usuarios del personal (alta con contraseña temporal, roles, activación) y matriz de permisos por rol
@Component({
  selector: 'app-users',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent],
  templateUrl: './users.component.html',
  styleUrl: './users.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class UsersComponent implements OnInit {
  private readonly api = inject(UsersApiService);
  private readonly payroll = inject(PayrollApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly tab = signal<'users' | 'roles'>('users');
  readonly users = signal<UserSummary[]>([]);
  readonly roles = signal<Role[]>([]);
  readonly employees = signal<EmployeeSummary[]>([]);
  readonly text = signal('');
  readonly creating = signal(false);
  readonly selected = signal<UserSummary | null>(null);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'SEGURIDAD'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'SEGURIDAD'));
  readonly me = computed(() => this.session.user()?.username);
  readonly staffRoles = computed(() => this.roles().filter((r) => r.activo && r.ambito === 'SISTEMA'));
  readonly roleNames = computed(() => new Map(this.roles().map((r) => [r.codigo, r.nombre])));
  readonly modules = computed(() => this.roles()[0]?.permisos.map((p) => ({ code: p.modulo, name: p.nombre })) ?? []);
  readonly visible = computed(() => {
    const t = this.text().trim().toLowerCase();
    return t
      ? this.users().filter((u) =>
          [u.nombreUsuario, u.nombreCompleto, u.correo].some((v) => v.toLowerCase().includes(t)),
        )
      : this.users();
  });
  draft = { idPersona: null as number | null, nombreUsuario: '', passwordTemporal: '', codigoRol: '' };
  newRole = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [users, roles] = await Promise.all([firstValueFrom(this.api.users()), firstValueFrom(this.api.roles())]);
      this.users.set(users);
      this.roles.set(roles);
      const current = this.selected();
      if (current) this.selected.set(users.find((u) => u.idUsuario === current.idUsuario) ?? null);
    });
  }

  roleName(code: string): string {
    return this.roleNames().get(code) ?? code;
  }

  // Los usuarios del personal se crean sobre un empleado activo (IdEmpleado = IdPersona)
  async startCreate(): Promise<void> {
    this.draft = { idPersona: null, nombreUsuario: '', passwordTemporal: '', codigoRol: this.staffRoles()[0]?.codigo ?? '' };
    this.form.reset();
    this.creating.set(true);
    if (!this.employees().length)
      await this.form.run(async () => {
        const page = await firstValueFrom(this.payroll.employees({ texto: '', idPuesto: null, activo: true }, 1, 100));
        this.employees.set(page.items);
      });
    if (this.form.error())
      this.form.fail('No se pudo cargar la lista de empleados: se necesita permiso de Planilla para verla.');
  }

  generatePassword(): void {
    const letters = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ';
    const digits = '23456789';
    const pick = (set: string, n: number) =>
      Array.from(crypto.getRandomValues(new Uint32Array(n)), (v) => set[v % set.length]).join('');
    this.draft.passwordTemporal = pick(letters, 7) + pick(digits, 3);
  }

  async create(): Promise<void> {
    const d = this.draft;
    if (!d.idPersona) return this.form.fail('Elige el empleado.');
    if (!USERNAME.test(d.nombreUsuario))
      return this.form.fail('El nombre de usuario debe tener de 4 a 50 caracteres: letras, números, punto, guion o guion bajo.');
    if (d.passwordTemporal.length < 8 || !/[A-Za-z]/.test(d.passwordTemporal) || !/\d/.test(d.passwordTemporal))
      return this.form.fail('La contraseña temporal debe tener al menos 8 caracteres, con letras y números.');
    if (!d.codigoRol) return this.form.fail('Elige el rol.');
    const ok = await this.form.run(() =>
      firstValueFrom(this.api.create({ ...d, idPersona: d.idPersona!, nombreUsuario: d.nombreUsuario.trim() })),
    );
    if (ok) {
      this.creating.set(false);
      this.list.notice.set(
        `Usuario ${d.nombreUsuario} creado. Entrégale la contraseña temporal: deberá cambiarla al iniciar sesión.`,
      );
      await this.load();
    }
  }

  open(user: UserSummary): void {
    this.newRole = '';
    this.form.reset();
    this.selected.set(user);
  }

  async addRole(): Promise<void> {
    const u = this.selected();
    if (!u || !this.newRole) return;
    const ok = await this.form.run(() => firstValueFrom(this.api.addRole(u.idUsuario, this.newRole)), 'Rol asignado.');
    if (ok) {
      this.newRole = '';
      await this.refresh();
    }
  }

  async removeRole(role: string): Promise<void> {
    const u = this.selected();
    if (!u || !confirm(`¿Quitar el rol ${this.roleName(role)} a ${u.nombreUsuario}?`)) return;
    const ok = await this.form.run(() => firstValueFrom(this.api.removeRole(u.idUsuario, role)), 'Rol quitado.');
    if (ok) await this.refresh();
  }

  async toggleActive(): Promise<void> {
    const u = this.selected();
    if (!u) return;
    const question = u.activo
      ? `¿Desactivar a ${u.nombreUsuario}? No podrá iniciar sesión y se cerrarán sus sesiones.`
      : `¿Reactivar a ${u.nombreUsuario}?`;
    if (!confirm(question)) return;
    const ok = await this.form.run(
      () => firstValueFrom(this.api.setActive(u.idUsuario, !u.activo)),
      u.activo ? 'Usuario desactivado.' : 'Usuario reactivado.',
    );
    if (ok) await this.refresh();
  }

  available(user: UserSummary): Role[] {
    return this.staffRoles().filter((r) => !user.roles.includes(r.codigo));
  }

  can(role: Role, module: string, action: 'puedeVer' | 'puedeCrear' | 'puedeEditar' | 'puedeAnular'): boolean {
    return role.permisos.find((p) => p.modulo === module)?.[action] ?? false;
  }

  private async refresh(): Promise<void> {
    const notice = this.form.notice();
    const users = await firstValueFrom(this.api.users()).catch(() => this.users());
    this.users.set(users);
    const current = this.selected();
    if (current) this.selected.set(users.find((u) => u.idUsuario === current.idUsuario) ?? null);
    this.form.notice.set(notice);
  }
}
