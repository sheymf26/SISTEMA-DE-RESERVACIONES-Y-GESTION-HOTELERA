import { CurrencyPipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  computed,
  input,
  signal,
} from '@angular/core';
import { RoomDto, RoomPhoto } from '../models/room-api';
import { ROOM_STATUS_LABELS } from '../models/room';
import { RoomPhotoComponent } from '../room-photo/room-photo.component';

@Component({
  selector: 'app-room-details',
  imports: [CurrencyPipe, RoomPhotoComponent],
  templateUrl: './room-details.component.html',
  styleUrl: './room-details.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomDetailsComponent {
  readonly room = input.required<RoomDto>();
  readonly selected = signal<number | null>(null);
  readonly labels = ROOM_STATUS_LABELS;
  readonly photo = computed<RoomPhoto | undefined>(
    () =>
      this.room().fotos.find((p) => p.idFoto === this.selected()) ??
      this.room().fotos.find((p) => p.esPrincipal) ??
      this.room().fotos[0],
  );
  readonly amenities = computed(() => [
    ...new Map(
      [
        ...this.room().tipo.amenidades,
        ...this.room().amenidadesEspecificas,
      ].map((a) => [a.idAmenidad, a]),
    ).values(),
  ]);
}
