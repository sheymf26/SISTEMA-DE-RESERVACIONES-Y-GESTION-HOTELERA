import {
  ChangeDetectionStrategy,
  Component,
  OnDestroy,
  input,
  model,
  signal,
} from '@angular/core';
import { RoomPhoto } from '../models/room-api';
import { RoomPhotoComponent } from '../room-photo/room-photo.component';

export interface PendingPhoto {
  key: string;
  file: File;
  preview: string;
}
export interface PhotoDraft {
  added: PendingPhoto[];
  removed: number[];
  principal: string | null;
}
export const emptyPhotoDraft = (): PhotoDraft => ({
  added: [],
  removed: [],
  principal: null,
});

@Component({
  selector: 'app-photo-editor',
  imports: [RoomPhotoComponent],
  templateUrl: './photo-editor.component.html',
  styleUrl: './photo-editor.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PhotoEditorComponent implements OnDestroy {
  readonly photos = input<RoomPhoto[]>([]);
  readonly disabled = input(false);
  readonly draft = model<PhotoDraft>(emptyPhotoDraft());
  readonly error = signal('');
  private readonly previews = new Set<string>();

  add(event: Event): void {
    const input = event.target as HTMLInputElement;
    this.error.set('');
    for (const file of Array.from(input.files ?? [])) {
      if (
        !['image/jpeg', 'image/png', 'image/webp'].includes(file.type) ||
        file.size === 0 ||
        file.size > 5 * 1024 * 1024
      ) {
        this.error.set('Selecciona archivos JPG, PNG o WebP de hasta 5 MB.');
        continue;
      }
      if (
        this.photos().filter((p) => !this.draft().removed.includes(p.idFoto))
          .length +
          this.draft().added.length >=
        12
      ) {
        this.error.set('Se permiten hasta 12 fotografías por habitación.');
        break;
      }
      const photo = {
        key: crypto.randomUUID(),
        file,
        preview: URL.createObjectURL(file),
      };
      this.previews.add(photo.preview);
      this.draft.update((d) => ({ ...d, added: [...d.added, photo] }));
    }
    input.value = '';
  }

  removeExisting(id: number): void {
    this.draft.update((d) => ({
      ...d,
      removed: [...d.removed, id],
      principal: d.principal === `existing:${id}` ? null : d.principal,
    }));
  }
  removeAdded(photo: PendingPhoto): void {
    this.draft.update((d) => ({
      ...d,
      added: d.added.filter((p) => p.key !== photo.key),
      principal: d.principal === photo.key ? null : d.principal,
    }));
    URL.revokeObjectURL(photo.preview);
    this.previews.delete(photo.preview);
  }
  principal(key: string): void {
    this.draft.update((d) => ({ ...d, principal: key }));
  }
  ngOnDestroy(): void {
    for (const preview of this.previews) URL.revokeObjectURL(preview);
  }
}
