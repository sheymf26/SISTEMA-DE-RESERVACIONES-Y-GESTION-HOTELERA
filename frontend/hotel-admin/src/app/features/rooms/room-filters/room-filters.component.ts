import {
  ChangeDetectionStrategy,
  Component,
  computed,
  input,
  model,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ROOM_STATUS_LABELS } from '../models/room';
import {
  ApiRoomFilters,
  EMPTY_API_FILTERS,
  RoomCatalogs,
} from '../models/room-api';

@Component({
  selector: 'app-room-filters',
  standalone: true,
  imports: [FormsModule],
  templateUrl: './room-filters.component.html',
  styleUrl: './room-filters.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomFiltersComponent {
  readonly filters = model<ApiRoomFilters>(EMPTY_API_FILTERS);
  readonly catalogs = input<RoomCatalogs | null>(null);
  readonly statusLabels = ROOM_STATUS_LABELS;
  readonly floors = computed(() =>
    [
      ...new Set(
        (this.catalogs()?.pisos ?? [])
          .filter(
            (p) =>
              !this.filters().building ||
              p.idEdificio === this.filters().building,
          )
          .map((p) => p.numero),
      ),
    ].sort((a, b) => a - b),
  );

  setFilter<Key extends keyof ApiRoomFilters>(
    key: Key,
    value: ApiRoomFilters[Key],
  ): void {
    this.filters.update((current) => ({
      ...current,
      [key]: value,
      ...(key === 'building' ? { floor: '' as const } : {}),
    }));
  }
}
