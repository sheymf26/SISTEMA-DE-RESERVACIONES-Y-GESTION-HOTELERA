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
import {
  Building,
  BuildingOccupancy,
  FacilitiesApiService,
  ROOM_STATE_LABELS,
  RoomState,
  RoomSummary,
  SETTABLE_STATES,
} from './facilities-api.service';

// Mapa de edificios y pisos con el estado de cada habitación y la ocupación del día
@Component({
  selector: 'app-buildings',
  standalone: true,
  imports: [FormsModule, DialogComponent],
  templateUrl: './buildings.component.html',
  styleUrl: './buildings.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class BuildingsComponent implements OnInit {
  private readonly api = inject(FacilitiesApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly labels = ROOM_STATE_LABELS;
  readonly states = Object.keys(ROOM_STATE_LABELS) as RoomState[];
  readonly settable = SETTABLE_STATES;
  readonly buildings = signal<Building[]>([]);
  readonly occupancy = signal<BuildingOccupancy[]>([]);
  readonly rooms = signal<RoomSummary[]>([]);
  readonly selected = signal<RoomSummary | null>(null);
  readonly canEdit = computed(() => this.session.can('puedeEditar'));
  readonly totals = computed(() => {
    const rooms = this.rooms();
    return this.states.map((s) => ({ state: s, count: rooms.filter((r) => r.estado === s).length }));
  });
  newState: RoomState = 'DISPONIBLE';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [buildings, occupancy, rooms] = await Promise.all([
        firstValueFrom(this.api.buildings()),
        firstValueFrom(this.api.occupancy()),
        firstValueFrom(this.api.rooms()),
      ]);
      this.buildings.set(buildings);
      this.occupancy.set(occupancy);
      this.rooms.set(rooms);
    });
  }

  stats(building: Building): BuildingOccupancy | undefined {
    return this.occupancy().find((o) => o.edificio === building.nombre || o.edificio === building.codigo);
  }

  // Pisos de arriba hacia abajo, como se ve el edificio
  floors(building: Building) {
    return [...building.pisos].sort((a, b) => b.numero - a.numero);
  }

  roomsOn(building: Building, floor: number): RoomSummary[] {
    return this.rooms()
      .filter((r) => (r.edificio === building.nombre || r.edificio === building.codigo) && r.piso === floor)
      .sort((a, b) => a.numeroEnPiso - b.numeroEnPiso);
  }

  open(room: RoomSummary): void {
    this.newState = room.estado === 'OCUPADA' ? 'DISPONIBLE' : room.estado;
    this.form.reset();
    this.selected.set(room);
  }

  async save(): Promise<void> {
    const room = this.selected();
    if (!room || room.estado === this.newState) return;
    const state = this.newState;
    const ok = await this.form.run(() => firstValueFrom(this.api.setState(room.idHabitacion, state)));
    if (ok) {
      this.rooms.update((list) => list.map((r) => (r.idHabitacion === room.idHabitacion ? { ...r, estado: state } : r)));
      this.selected.set(null);
      this.occupancy.set(await firstValueFrom(this.api.occupancy()).catch(() => this.occupancy()));
    }
  }
}
