import { HttpClient } from '@angular/common/http';
import {
  ChangeDetectionStrategy,
  Component,
  effect,
  inject,
  input,
  signal,
} from '@angular/core';
import { IconComponent } from '../../../shared/icon/icon.component';

@Component({
  selector: 'app-room-photo',
  standalone: true,
  imports: [IconComponent],
  template: `@if (source(); as image) {
      <img
        [src]="image"
        [alt]="alt()"
        loading="lazy"
        (error)="source.set(null)"
      />
    } @else {
      <div class="placeholder">
        <app-icon name="bed" /><span>Fotografía de la habitación</span>
      </div>
    }`,
  styles: `
    :host {
      display: block;
      width: 100%;
      height: 100%;
      min-height: 140px;
    }
    img {
      display: block;
      width: 100%;
      height: 100%;
      object-fit: cover;
    }
    .placeholder {
      height: 100%;
      min-height: 140px;
      display: grid;
      place-content: center;
      justify-items: center;
      gap: 12px;
      color: var(--muted);
      background: var(--surface);
      font-size: 0.75rem;
    }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomPhotoComponent {
  readonly url = input<string | null>(null);
  readonly alt = input('Fotografía de habitación');
  readonly source = signal<string | null>(null);
  private readonly http = inject(HttpClient);

  constructor() {
    effect((cleanup) => {
      const url = this.url();
      this.source.set(null);
      if (!url || !/^\/api\/habitaciones\/\d+\/fotos\/\d+\/archivo$/.test(url))
        return;
      let objectUrl: string | null = null;
      const request = this.http.get(url, { responseType: 'blob' }).subscribe({
        next: (blob) => {
          objectUrl = URL.createObjectURL(blob);
          this.source.set(objectUrl);
        },
        error: () => this.source.set(null),
      });
      cleanup(() => {
        request.unsubscribe();
        if (objectUrl) URL.revokeObjectURL(objectUrl);
      });
    });
  }
}
