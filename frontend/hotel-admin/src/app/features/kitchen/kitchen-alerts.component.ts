import { ChangeDetectionStrategy, Component, computed, inject } from '@angular/core';
import { RouterLink } from '@angular/router';
import { KitchenAlertsService } from './kitchen-alerts.service';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';

@Component({
  selector: 'app-kitchen-alerts', standalone: true, imports: [RouterLink], changeDetection: ChangeDetectionStrategy.OnPush,
  template: `@if (alerts.eligible()) {
    <section class="kitchen-alerts" [class.pending]="alerts.pending() > 0" aria-label="Alertas de Cocina">
      <div><strong>Cocina · {{ alerts.notifications.summary() ? alerts.pending() + ' sin aceptar' : 'Consultando pendientes' }}</strong>
        <p role="status">@if (alerts.notifications.disconnected()) { Sin conexión: estado pendiente de confirmar. Las alertas conservan los últimos pedidos conocidos. }
        @if (alerts.blocked()) { El navegador bloqueó o suspendió el audio. Pulsa Activar alertas para intentarlo de nuevo. }
        @else if (!alerts.enabled()) { Activa el sonido al iniciar tu turno. }
        @else if (alerts.muted()) { Silencio temporal: {{ alerts.secondsMuted() }} s. }
        @else if (alerts.volume() === 0) { Volumen en cero; las alertas visuales siguen activas. }
        @else { Sonido activado: se repetirá mientras existan pedidos sin aceptar. }</p>
      </div>
      <div class="controls">
        @if (!alerts.enabled() || alerts.blocked()) { <button type="button" (click)="alerts.enable()">Activar alertas</button> }
        @else { <button type="button" (click)="alerts.disable()">Finalizar turno sonoro</button> }
        <label>Volumen <input aria-label="Volumen de alertas de Cocina" type="range" min="0" max="100" [value]="alerts.volume()" (input)="alerts.setVolume(+$any($event.target).value)"> {{ alerts.volume() }} %</label>
        @if(alerts.muted()) { <button type="button" (click)="alerts.unmute()">Reanudar sonido</button> }
        @else { <button type="button" (click)="alerts.mute()" [disabled]="!alerts.enabled()">Silenciar 2 minutos</button> }
        @if (isCook()) { <a routerLink="/cocina">Abrir Cocina</a> }
      </div>
    </section>
  }`,
  styles: [`.kitchen-alerts{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:12px;padding:12px 24px;background:var(--surface);border-bottom:1px solid var(--border);font-size:.8rem}.kitchen-alerts.pending{border-left:5px solid #b42318;background:#fff3ef}p{margin:5px 0 0;max-width:700px;line-height:1.4}.controls{display:flex;flex-wrap:wrap;align-items:center;gap:10px}button,a{padding:7px 10px;background:white;color:var(--green);border:1px solid var(--border);border-radius:6px;font:inherit;text-decoration:none}label{display:flex;align-items:center;gap:6px}input{width:85px}@media(max-width:560px){.kitchen-alerts{padding:12px 18px}}`],
})
export class KitchenAlertsComponent {
  readonly alerts = inject(KitchenAlertsService);
  private readonly session = inject(SESSION_GATEWAY);
  // El acceso directo es solo para el personal de cocina; el resto entra por el menú
  readonly isCook = computed(() => this.session.user()?.roles.some((r) => /cocin/i.test(r)) ?? false);
}
