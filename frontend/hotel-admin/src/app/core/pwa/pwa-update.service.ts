import { DOCUMENT } from '@angular/common';
import {
  ApplicationRef,
  DestroyRef,
  Injectable,
  InjectionToken,
  inject,
  signal,
} from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { SwUpdate } from '@angular/service-worker';
import { first } from 'rxjs';
import { ApiActivityService } from './api-activity.service';

export type PwaUpdateState = 'none' | 'ready' | 'failed' | 'unrecoverable';

export interface PwaNavigation {
  confirm(message: string): boolean;
  reload(): void;
  recover(): void;
}

// La recuperación solicita una navegación de red solo para esta carga.
export const PWA_NAVIGATION = new InjectionToken<PwaNavigation>('PWA_NAVIGATION', {
  providedIn: 'root',
  factory: () => {
    const win = inject(DOCUMENT).defaultView;
    return {
      confirm: (message) => win?.confirm(message) ?? false,
      reload: () => win?.location.reload(),
      recover: () => {
        if (!win) return;
        const url = new URL(win.location.href);
        url.searchParams.set('ngsw-bypass', '');
        win.location.assign(url.href);
      },
    };
  },
});

@Injectable({ providedIn: 'root' })
export class PwaUpdateService {
  private readonly sw = inject(SwUpdate);
  private readonly app = inject(ApplicationRef);
  private readonly document = inject(DOCUMENT);
  private readonly destroy = inject(DestroyRef);
  private readonly navigation = inject(PWA_NAVIGATION);
  private readonly activity = inject(ApiActivityService);
  private readonly window = this.document.defaultView;
  private timer?: number;
  private checking = false;
  private lastCheck = 0;

  readonly state = signal<PwaUpdateState>('none');
  readonly pendingWrites = this.activity.pendingWrites.asReadonly();

  constructor() {
    if (!this.sw.isEnabled || !this.window) return;

    this.sw.versionUpdates.pipe(takeUntilDestroyed(this.destroy)).subscribe((event) => {
      if (event.type === 'VERSION_READY' && this.state() !== 'unrecoverable')
        this.state.set('ready');
      else if (event.type === 'VERSION_INSTALLATION_FAILED' && this.state() === 'none')
        this.state.set('failed');
    });
    this.sw.unrecoverable.pipe(takeUntilDestroyed(this.destroy)).subscribe(() => {
      this.state.set('unrecoverable');
    });

    const visible = () => {
      if (this.document.visibilityState === 'visible') void this.checkForUpdate();
    };
    const online = () => void this.checkForUpdate();
    this.document.addEventListener('visibilitychange', visible);
    this.window.addEventListener('online', online);
    this.destroy.onDestroy(() => {
      this.document.removeEventListener('visibilitychange', visible);
      this.window?.removeEventListener('online', online);
      if (this.timer !== undefined) this.window?.clearInterval(this.timer);
    });

    // La comprobación periódica empieza después de la estabilización inicial.
    this.app.isStable.pipe(first(Boolean), takeUntilDestroyed(this.destroy)).subscribe(() => {
      const ready = this.window?.navigator.serviceWorker?.ready;
      if (ready) void ready.then(() => this.checkForUpdate()).catch(() => {});
      else void this.checkForUpdate();
      this.timer = this.window?.setInterval(() => void this.checkForUpdate(), 15 * 60_000);
    });
  }

  async checkForUpdate(force = false): Promise<void> {
    if (!this.sw.isEnabled || this.checking || this.state() === 'unrecoverable') return;
    if (!force && Date.now() - this.lastCheck < 60_000) return;
    this.lastCheck = Date.now();
    this.checking = true;
    try {
      await this.sw.checkForUpdate();
    } catch {
      // Una caída de red no invalida los recursos que ya funcionan.
      // El siguiente intervalo, regreso a la pestaña o clic en Reintentar consulta de nuevo.
    } finally {
      this.checking = false;
    }
  }

  applyUpdate(): void {
    const state = this.state();
    if (state !== 'ready' && state !== 'unrecoverable') return;
    if (this.pendingWrites() > 0) return;
    if (!this.navigation.confirm('Se recargará el sistema. Guarda cualquier formulario o reserva pendiente antes de continuar. ¿Actualizar ahora?')) return;
    if (state === 'unrecoverable') this.navigation.recover();
    else this.navigation.reload();
  }
}
