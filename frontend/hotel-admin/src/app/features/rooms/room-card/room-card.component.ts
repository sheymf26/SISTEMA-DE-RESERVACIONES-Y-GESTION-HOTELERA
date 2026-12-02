import {
  ChangeDetectionStrategy,
  Component,
  computed,
  input,
  output,
  signal,
} from '@angular/core';
import { IonButton } from '@ionic/angular';
import { IconComponent } from '../../../shared/icon/icon.component';
import { RoomCardData, ROOM_STATUS_LABELS } from '../models/room';
import { RoomPhotoComponent } from '../room-photo/room-photo.component';

@Component({
  selector: 'app-room-card',
  standalone: true,
  imports: [IonButton, IconComponent, RoomPhotoComponent],
  templateUrl: './room-card.component.html',
  styleUrl: './room-card.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomCardComponent {
  readonly room = input<RoomCardData | null>(null);
  readonly canEdit = input(false);
  readonly details = output<void>();
  readonly edit = output<void>();
  private readonly failedPhotoUrl = signal<string | null>(null);
  readonly statusLabels = ROOM_STATUS_LABELS;
  readonly photoUrl = computed(() => {
    const url = this.room()?.photoUrl?.trim();
    return url && url !== this.failedPhotoUrl() ? url : null;
  });
  readonly priceLabel = computed(() => {
    const room = this.room();

    if (!room || room.pricePerNight === null) {
      return null;
    }

    return new Intl.NumberFormat('es-CR', {
      style: 'currency',
      currency: room.currency,
      maximumFractionDigits: 2,
    }).format(room.pricePerNight);
  });

  onPhotoError(): void {
    this.failedPhotoUrl.set(this.room()?.photoUrl?.trim() ?? null);
  }
}
