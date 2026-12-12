import { textError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { MaintenanceApiService, PRIORITIES } from '../maintenance/maintenance-api.service';
import { CleaningPanel, CleaningRecord, CleaningRoom, HousekeepingApiService } from './housekeeping-api.service';

type Mode = 'finish' | 'problem' | 'detail';

// Limpieza (camarista): el check-out deja la habitación pendiente; al finalizar queda disponible salvo daños abiertos
@Component({
  selector: 'app-housekeeping',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent],
  templateUrl: './housekeeping.component.html',
  styleUrl: './housekeeping.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class HousekeepingComponent implements OnInit {
  private readonly api = inject(HousekeepingApiService);
  private readonly maintenance = inject(MaintenanceApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly priorities = PRIORITIES;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly panel = signal<CleaningPanel | null>(null);
  readonly rooms = signal<CleaningRoom[]>([]);
  readonly state = signal('');
  readonly building = signal<number | null>(null);
  readonly mode = signal<Mode | null>(null);
  readonly current = signal<CleaningRoom | null>(null);
  readonly history = signal<CleaningRecord[]>([]);
  readonly canClean = computed(() => this.session.can('puedeEditar', 'LIMPIEZA'));
  readonly canReport = computed(() => this.session.can('puedeCrear', 'MANTENIMIENTO'));
  readonly buildings = computed(() => {
    const seen = new Map<number, string>();
    for (const r of this.rooms()) seen.set(r.idEdificio, r.edificio);
    return [...seen].map(([id, name]) => ({ id, name })).sort((a, b) => a.name.localeCompare(b.name));
  });
  readonly visible = computed(() =>
    this.rooms().filter(
      (r) => (!this.state() || r.estadoLimpieza === this.state()) && (!this.building() || r.idEdificio === this.building()),
    ),
  );
  notes = '';
  priority = 'MEDIA';
  outOfService = false;

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [panel, rooms] = await Promise.all([
        firstValueFrom(this.api.panel()),
        firstValueFrom(this.api.rooms(null, null)),
      ]);
      this.panel.set(panel);
      this.rooms.set(rooms.items);
    });
  }

  async start(room: CleaningRoom): Promise<void> {
    const ok = await this.list.run(() => firstValueFrom(this.api.start(room.idHabitacion)));
    if (ok) await this.reload(`Limpieza de ${room.habitacion} iniciada.`);
  }

  open(mode: Mode, room: CleaningRoom): void {
    this.form.reset();
    this.current.set(room);
    this.notes = '';
    this.priority = 'MEDIA';
    this.outOfService = false;
    this.history.set([]);
    this.mode.set(mode);
    if (mode === 'detail')
      void this.form.run(async () => this.history.set(await firstValueFrom(this.api.history(room.idHabitacion))));
  }

  close(): void {
    if (!this.form.busy()) this.mode.set(null);
  }

  async finish(): Promise<void> {
    const error = textError(this.notes, 'las observaciones', 300, false);
    if (error) return this.form.fail(error);
    const room = this.current();
    if (!room) return;
    let state = '';
    const ok = await this.form.run(async () => {
      state = (await firstValueFrom(this.api.finish(room.idHabitacion, this.notes.trim() || null))).estado;
    });
    if (ok) {
      this.mode.set(null);
      await this.reload(
        state === 'DISPONIBLE'
          ? `${room.habitacion} quedó limpia y disponible.`
          : `${room.habitacion} quedó limpia, pero sigue en ${humanize(state).toLowerCase()} por un daño abierto.`,
      );
    }
  }

  // El problema se registra como solicitud de mantenimiento de la habitación
  async reportProblem(): Promise<void> {
    const room = this.current();
    if (!room) return;
    const error = textError(this.notes, 'la descripción del problema', 500);
    if (error) return this.form.fail(error);
    let code = '';
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(
        this.maintenance.report({
          descripcion: this.notes.trim(),
          idHabitacion: room.idHabitacion,
          ubicacion: null,
          prioridad: this.priority,
          fueraDeServicio: this.outOfService,
          idTecnico: null,
        }),
      );
      code = result.solicitud.codigoSolicitud;
    });
    if (ok) {
      this.mode.set(null);
      await this.reload(`Problema reportado a mantenimiento (${code}).`);
    }
  }

  private async reload(message: string): Promise<void> {
    await this.load();
    if (!this.list.error()) this.list.notice.set(message);
  }
}
