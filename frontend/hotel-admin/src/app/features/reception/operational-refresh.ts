import { DestroyRef, effect, inject, untracked } from '@angular/core';
import { NotificationsApiService } from '../notifications/notifications-api.service';

// El flujo compartido despierta las vistas; el respaldo temporal también cruza cambios de hora/medianoche.
export function watchOperationalChanges(refresh: () => void, paused: () => boolean = () => false): void {
  const events = inject(NotificationsApiService); const destroy = inject(DestroyRef);
  let pending = false; let disposed = false;
  const request = () => { if (disposed) return; if (paused()) pending = true; else { pending = false; refresh(); } };
  effect(() => { if (events.receptionRevision()) untracked(request); });
  effect(() => { if (!paused() && pending) untracked(request); });
  const timer = setInterval(request, 30000);
  destroy.onDestroy(() => { disposed = true; clearInterval(timer); });
}
