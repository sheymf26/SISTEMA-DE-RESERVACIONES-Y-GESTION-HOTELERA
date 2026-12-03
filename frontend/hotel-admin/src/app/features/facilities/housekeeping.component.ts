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
import { ActivatedRoute } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { addDays, today } from '../../shared/format';
import {
  FacilitiesApiService,
  ROOM_STATE_LABELS,
  RoomBlock,
  RoomState,
  RoomSummary,
} from './facilities-api.service';

// Limpieza: habitaciones por limpiar. Mantenimiento: averías, fuera de servicio y bloqueos por fechas
@Component({
  selector: 'app-housekeeping',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent],
  templateUrl: './housekeeping.component.html',
  styleUrl: './housekeeping.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class HousekeepingComponent implements OnInit {
  private readonly api = inject(FacilitiesApiService);
  private readonly session = inject(ApiSessionService);
  readonly maintenance = inject(ActivatedRoute).snapshot.routeConfig?.path === 'mantenimiento';
  readonly title = this.maintenance ? 'Mantenimiento' : 'Limpieza';
  readonly labels = ROOM_STATE_LABELS;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly rooms = signal<RoomSummary[]>([]);
  readonly building = signal('');
  readonly blocksRoom = signal<RoomSummary | null>(null);
  readonly blocks = signal<RoomBlock[]>([]);
  readonly reporting = signal(false);
  readonly canEdit = computed(() => this.session.can('puedeEditar'));
  readonly buildings = computed(() => [...new Set(this.rooms().map((r) => r.edificio))].sort());
  readonly pending = computed(() =>
    this.rooms().filter(
      (r) =>
        (this.maintenance ? r.estado === 'MANTENIMIENTO' || r.estado === 'FUERA_SERVICIO' : r.estado === 'LIMPIEZA') &&
        (!this.building() || r.edificio === this.building()),
    ),
  );
  // Habitaciones que se pueden enviar a limpieza o reportar para mantenimiento
  readonly candidates = computed(() =>
    this.rooms().filter((r) => (this.maintenance ? r.estado !== 'MANTENIMIENTO' && r.estado !== 'FUERA_SERVICIO' : r.estado === 'DISPONIBLE')),
  );
  reportRoom: number | null = null;
  reportState: RoomState = 'MANTENIMIENTO';
  blockFrom = today();
  blockTo = addDays(today(), 1);
  blockReason = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => this.rooms.set(await firstValueFrom(this.api.rooms())));
  }

  async setState(room: RoomSummary, state: RoomState, message: string): Promise<boolean> {
    const ok = await this.list.run(() => firstValueFrom(this.api.setState(room.idHabitacion, state)), message);
    if (ok) this.rooms.update((list) => list.map((r) => (r.idHabitacion === room.idHabitacion ? { ...r, estado: state } : r)));
    return ok;
  }

  startReport(): void {
    this.reportRoom = null;
    this.reportState = this.maintenance ? 'MANTENIMIENTO' : 'LIMPIEZA';
    this.form.reset();
    this.reporting.set(true);
  }

  async report(): Promise<void> {
    const room = this.rooms().find((r) => r.idHabitacion === this.reportRoom);
    if (!room) return this.form.fail('Elige la habitación.');
    const ok = await this.form.run(() => firstValueFrom(this.api.setState(room.idHabitacion, this.reportState)));
    if (ok) {
      const state = this.reportState;
      this.rooms.update((list) => list.map((r) => (r.idHabitacion === room.idHabitacion ? { ...r, estado: state } : r)));
      this.reporting.set(false);
    }
  }

  async openBlocks(room: RoomSummary): Promise<void> {
    this.blocksRoom.set(room);
    this.blocks.set([]);
    this.blockFrom = today();
    this.blockTo = addDays(today(), 1);
    this.blockReason = '';
    this.form.reset();
    await this.form.run(async () => this.blocks.set(await firstValueFrom(this.api.blocks(room.idHabitacion, true))));
  }

  async addBlock(): Promise<void> {
    const room = this.blocksRoom();
    if (!room) return;
    if (!this.blockReason.trim()) return this.form.fail('Indica el motivo del bloqueo.');
    if (!this.blockFrom || !this.blockTo || this.blockTo < this.blockFrom)
      return this.form.fail('La fecha final no puede ser anterior a la inicial.');
    await this.form.run(async () => {
      await firstValueFrom(
        this.api.createBlock(room.idHabitacion, {
          fechaDesde: this.blockFrom,
          fechaHasta: this.blockTo,
          motivo: this.blockReason.trim(),
        }),
      );
      this.blockReason = '';
      this.blocks.set(await firstValueFrom(this.api.blocks(room.idHabitacion, true)));
    }, 'Bloqueo registrado: la habitación no se ofrecerá en esas fechas.');
  }

  async cancelBlock(block: RoomBlock): Promise<void> {
    const room = this.blocksRoom();
    if (!room || !confirm('¿Anular este bloqueo? La habitación volverá a ofrecerse en esas fechas.')) return;
    await this.form.run(async () => {
      await firstValueFrom(this.api.cancelBlock(room.idHabitacion, block.idBloqueo));
      this.blocks.set(await firstValueFrom(this.api.blocks(room.idHabitacion, true)));
    }, 'Bloqueo anulado.');
  }
}
