import { textError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { PagerComponent } from '../../shared/pager/pager.component';
import { APPROVAL_TYPES, ApprovalPanel, ApprovalRequest, ApprovalsApiService } from './approvals-api.service';

type View = 'pending' | 'history' | 'mine';
const PAGE_SIZE = 20;

// Aprobaciones: el Jefe General aprueba o rechaza; cualquier empleado ve y retira las solicitudes que hizo
@Component({
  selector: 'app-approvals',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent, PagerComponent],
  templateUrl: './approvals.component.html',
  styleUrl: './approvals.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ApprovalsComponent implements OnInit {
  private readonly api = inject(ApprovalsApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly types = APPROVAL_TYPES;
  readonly typeCodes = Object.keys(APPROVAL_TYPES);
  readonly pageSize = PAGE_SIZE;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly canReview = computed(() => this.session.can('puedeVer', 'APROBACIONES'));
  readonly canResolve = computed(() => this.session.can('puedeEditar', 'APROBACIONES'));
  readonly canRequest = computed(() => this.session.can('puedeCrear', 'APROBACIONES'));
  readonly view = signal<View>(this.session.can('puedeVer', 'APROBACIONES') ? 'pending' : 'mine');
  readonly panel = signal<ApprovalPanel | null>(null);
  readonly requests = signal<ApprovalRequest[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly selected = signal<ApprovalRequest | null>(null);
  readonly decision = signal<'approve' | 'reject' | 'withdraw' | null>(null);
  readonly requesting = signal(false);
  state = '';
  type = '';
  reason = '';
  summary = '';

  ngOnInit(): void {
    void this.load(1);
  }

  setView(view: View): void {
    this.view.set(view);
    this.state = '';
    this.type = '';
    void this.load(1);
  }

  async load(page = this.page()): Promise<void> {
    this.page.set(page);
    const view = this.view();
    await this.list.run(async () => {
      const filter = {
        estado: view === 'pending' ? 'PENDIENTE' : this.state || null,
        tipo: this.type || null,
        pagina: page,
        tamano: PAGE_SIZE,
      };
      const [panel, result] = await Promise.all([
        this.canReview() ? firstValueFrom(this.api.panel()) : Promise.resolve(null),
        firstValueFrom(this.api.list(filter, view === 'mine')),
      ]);
      this.panel.set(panel);
      this.requests.set(result.items);
      this.total.set(result.total);
    });
  }

  isMine(request: ApprovalRequest): boolean {
    return String(request.solicitadoPor) === this.session.user()?.id;
  }

  async open(request: ApprovalRequest): Promise<void> {
    this.decision.set(null);
    this.reason = '';
    this.form.reset();
    this.selected.set(request);
    await this.form.run(async () => this.selected.set(await firstValueFrom(this.api.get(request.idSolicitud))));
  }

  closeDetail(): void {
    if (this.form.busy()) return;
    this.selected.set(null);
  }

  decide(decision: 'approve' | 'reject' | 'withdraw'): void {
    this.form.reset();
    this.reason = '';
    this.decision.set(decision);
  }

  async confirm(): Promise<void> {
    const request = this.selected();
    const decision = this.decision();
    if (!request || !decision) return;
    const reason = this.reason.trim();
    const error = textError(reason, 'el motivo', 500, decision !== 'withdraw');
    if (error) return this.form.fail(error);
    if (decision !== 'withdraw' && !reason) return this.form.fail('Indica el motivo de la decisión.');
    const messages = {
      approve: `${request.codigoSolicitud} aprobada; la operación ya se aplicó.`,
      reject: `${request.codigoSolicitud} rechazada.`,
      withdraw: `${request.codigoSolicitud} retirada.`,
    };
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(
        decision === 'approve'
          ? this.api.approve(request.idSolicitud, reason)
          : decision === 'reject'
            ? this.api.reject(request.idSolicitud, reason)
            : this.api.withdraw(request.idSolicitud, reason || null),
      );
      this.selected.set(result);
    }, messages[decision]);
    if (ok) {
      this.decision.set(null);
      void this.load();
    }
  }

  startRequest(): void {
    this.form.reset();
    this.summary = '';
    this.reason = '';
    this.requesting.set(true);
  }

  // Otra excepción administrativa: si la registra el Jefe General queda aprobada en el acto
  async submitRequest(): Promise<void> {
    const error = textError(this.summary, 'el resumen', 300) ?? textError(this.reason, 'el motivo', 500);
    if (error) return this.form.fail(error);
    const result: { request?: ApprovalRequest } = {};
    const ok = await this.form.run(async () => {
      result.request = await firstValueFrom(this.api.exception(this.summary.trim(), this.reason.trim()));
    });
    const request = result.request;
    if (ok && request) {
      this.requesting.set(false);
      await this.load(1);
      this.list.notice.set(
        request.estado === 'PENDIENTE'
          ? `Quedó pendiente del Jefe General (${request.codigoSolicitud}).`
          : `Excepción registrada y aprobada (${request.codigoSolicitud}).`,
      );
    }
  }

  // Datos de la operación como pares legibles: "PrecioNocheAnterior" → "Precio noche anterior"
  facts(request: ApprovalRequest): { label: string; value: string }[] {
    return Object.entries(request.operacion ?? {})
      .filter(([key]) => !/^Id[A-Z]/.test(key))
      .map(([key, value]) => ({
        label: key.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/^./, (c) => c.toUpperCase()).replace(/ ([A-Z])/g, (_, c) => ' ' + c.toLowerCase()),
        value: typeof value === 'number' ? value.toLocaleString('es-CR') : typeof value === 'string' ? humanize(value) : String(value ?? '—'),
      }));
  }
}
