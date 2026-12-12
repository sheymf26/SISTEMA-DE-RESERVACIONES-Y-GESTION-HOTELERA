import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnDestroy, computed, effect, inject, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiAction, humanize } from '../../shared/action';
import { ApiSessionService } from '../../core/session/api-session.service';
import { HOTEL_MODULES, canAccessModule } from '../../core/navigation/module-catalog';
import { HotelNotification, NotificationDay, NotificationsApiService, NotificationView, Priority, costaRicaDay, monthDays, utcDate } from './notifications-api.service';

@Component({
  selector: 'app-notifications', standalone: true, imports: [FormsModule, DatePipe, RouterLink],
  templateUrl: './notifications.component.html', styleUrl: './notifications.component.scss', changeDetection: ChangeDetectionStrategy.OnPush,
})
export class NotificationsComponent implements OnDestroy {
  readonly api = inject(NotificationsApiService);
  private readonly session = inject(ApiSessionService);
  readonly action = new ApiAction();
  readonly humanize = humanize;
  readonly utcDate = utcDate;
  readonly items = signal<HotelNotification[]>([]);
  readonly days = signal<NotificationDay[]>([]);
  readonly month = signal(costaRicaDay().slice(0, 7));
  readonly grid = computed(() => monthDays(this.month()));
  readonly view = signal<NotificationView>('TODAS');
  readonly selectedDay = signal('');
  readonly page = signal(1);
  readonly busy = signal(false);
  readonly error = signal('');
  readonly total = signal(0);
  readonly monthLabel = computed(() => new Intl.DateTimeFormat('es-CR', { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(`${this.month()}-01T12:00:00Z`)));
  readonly cards: { view: NotificationView; label: string; key: 'sinLeer' | 'hoy' | 'ayer' | 'importantes' | 'leidas' }[] = [
    { view: 'SIN_LEER', label: 'Sin leer', key: 'sinLeer' }, { view: 'HOY', label: 'Hoy', key: 'hoy' },
    { view: 'AYER', label: 'Ayer', key: 'ayer' }, { view: 'IMPORTANTES', label: 'Importantes', key: 'importantes' }, { view: 'LEIDAS', label: 'Leídas', key: 'leidas' },
  ];
  priority = ''; type = ''; department = '';
  title = ''; description = ''; scheduled = ''; reminderPriority: Priority = 'MEDIA';
  private reminderKey = crypto.randomUUID();
  private reminderFingerprint = '';
  private sequence = 0;
  private disposed = false;
  constructor() { effect(() => { this.api.revision(); untracked(() => void this.load()); }); }
  ngOnDestroy() { this.disposed = true; this.sequence++; }
  dayInfo(day: string) { return this.days().find(d => d.fecha.slice(0, 10) === day); }
  setView(view: NotificationView) { this.view.set(view); this.selectedDay.set(''); this.page.set(1); void this.load(); }
  selectDay(day: string) { this.selectedDay.set(day); this.view.set('TODAS'); this.page.set(1); void this.load(); }
  changeMonth(step: number) {
    const d = new Date(`${this.month()}-01T12:00:00Z`); d.setUTCMonth(d.getUTCMonth() + step);
    this.month.set(d.toISOString().slice(0, 7)); this.selectedDay.set(''); this.page.set(1); void this.load();
  }
  filter() { this.page.set(1); void this.load(); }
  async load(page = this.page()) {
    const request = ++this.sequence;
    this.page.set(page); this.busy.set(true); this.error.set('');
    try {
      const [items, days] = await Promise.all([
        firstValueFrom(this.api.list({ vista: this.view(), prioridad: this.priority, tipo: this.type, departamento: this.department, fecha: this.selectedDay(), pagina: page })),
        firstValueFrom(this.api.calendar(this.month())),
      ]);
      if (request !== this.sequence || this.disposed) return;
      this.items.set(items); this.total.set(items[0]?.totalRegistros ?? 0); this.days.set(days);
    } catch { if (request === this.sequence && !this.disposed) this.error.set('No se pudieron consultar los avisos. Reintente; la lista puede estar desactualizada.'); }
    finally { if (request === this.sequence && !this.disposed) this.busy.set(false); }
  }
  link(item: HotelNotification): string | null {
    const module = HOTEL_MODULES.find(m => m.path === item.ruta), user = this.session.user();
    return module && user && canAccessModule(module, user.roles, user.permissions) ? `/${module.path}` : null;
  }
  async read(item: HotelNotification) {
    await this.action.run(async () => { await firstValueFrom(this.api.read(item.idNotificacion)); await this.refresh(); });
  }
  async readAll() {
    const until = this.api.summary()?.ultimoId;
    if (!until) return;
    await this.action.run(async () => { await firstValueFrom(this.api.readAll(until)); await this.refresh(); }, 'Se marcaron los avisos disponibles. Las operaciones conservan su estado.');
  }
  private async refresh() {
    const value = await firstValueFrom(this.api.refresh());
    if (!this.disposed) { this.api.acceptSummary(value); await this.load(); }
  }
  async createReminder() {
    if (!this.title.trim() || !this.description.trim() || !this.scheduled) { this.action.fail('Complete título, descripción y fecha.'); return; }
    const date = new Date(`${this.scheduled}${this.scheduled.length === 16 ? ':00' : ''}-06:00`);
    if (!Number.isFinite(date.getTime()) || date.getTime() <= Date.now()) { this.action.fail('Seleccione una fecha futura en horario de Costa Rica.'); return; }
    const fingerprint = JSON.stringify([this.title.trim(), this.description.trim(), this.reminderPriority, date.toISOString()]);
    if (fingerprint !== this.reminderFingerprint) { this.reminderKey = crypto.randomUUID(); this.reminderFingerprint = fingerprint; }
    await this.action.run(async () => {
      await firstValueFrom(this.api.reminder({ clave: this.reminderKey, titulo: this.title.trim(), descripcion: this.description.trim(), prioridad: this.reminderPriority, fechaProgramadaUtc: date.toISOString() }));
      if (this.disposed) return;
      this.reminderKey = crypto.randomUUID(); this.title = ''; this.description = ''; this.scheduled = ''; await this.refresh();
    }, 'Recordatorio personal guardado.');
  }
  async cancel(item: HotelNotification) {
    await this.action.run(async () => { await firstValueFrom(this.api.cancel(item.idNotificacion)); await this.refresh(); }, 'Recordatorio cancelado; el historial se conserva.');
  }
}
