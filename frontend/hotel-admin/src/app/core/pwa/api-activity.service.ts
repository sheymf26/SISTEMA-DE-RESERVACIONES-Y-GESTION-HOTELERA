import { Injectable, signal } from '@angular/core';

// Impide recargar mientras una operación de escritura aún espera respuesta.
@Injectable({ providedIn: 'root' })
export class ApiActivityService {
  readonly pendingWrites = signal(0);

  beginWrite(): void {
    this.pendingWrites.update((count) => count + 1);
  }

  endWrite(): void {
    this.pendingWrites.update((count) => Math.max(0, count - 1));
  }
}
