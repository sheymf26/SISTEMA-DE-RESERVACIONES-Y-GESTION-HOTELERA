import { HttpClient } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, OnInit, inject, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { apiError } from '../core/session/api-session.service';

export interface PolicyAcceptance { version: number; acepta: boolean }

@Component({
  selector: 'app-cancellation-policy', standalone: true, imports: [FormsModule],
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <section aria-label="Política de cancelaciones y devoluciones">
      <h4>Política de cancelaciones y devoluciones</h4>
      @if (policy(); as p) {
        <p>Versión {{ p.version }} · {{ p.descripcion }}</p>
        <p>La devolución se registra por separado. El registro interno no realiza transferencias bancarias.</p>
        <label><input type="checkbox" [ngModel]="accepted()" [ngModelOptions]="{standalone: true}"
          (ngModelChange)="accept($event)" />
          He informado al huésped sobre la política de cancelaciones y devoluciones del hotel.
        </label>
      } @else if (error()) {
        <p role="alert">{{ error() }}</p><button type="button" (click)="load()">Reintentar</button>
      } @else { <p role="status">Consultando la política vigente…</p> }
    </section>`,
})
export class CancellationPolicyComponent implements OnInit {
  private readonly http = inject(HttpClient);
  readonly changed = output<PolicyAcceptance | null>();
  readonly policy = signal<{ version: number; descripcion: string } | null>(null);
  readonly accepted = signal(false);
  readonly error = signal('');
  ngOnInit(): void { this.load(); }
  load(): void {
    this.policy.set(null); this.accepted.set(false); this.changed.emit(null); this.error.set('');
    this.http.get<{ version: number; descripcion: string }>('/api/politicas-cancelacion/vigente').subscribe({
      next: p => this.policy.set(p), error: e => this.error.set(apiError(e)),
    });
  }
  accept(value: boolean): void {
    this.accepted.set(value);
    const p = this.policy();
    this.changed.emit(p ? { version: p.version, acepta: value } : null);
  }
}
