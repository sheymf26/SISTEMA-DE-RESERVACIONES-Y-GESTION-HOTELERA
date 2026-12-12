import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, saveBlob } from '../../shared/format';
import { PagerComponent } from '../../shared/pager/pager.component';
import { invoiceDocument, invoiceId, invoiceLabel, invoiceMode } from './invoice-print';
import {
  BillingApiService,
  DOCUMENT_LABELS,
  EMPTY_INVOICE_FILTERS,
  Invoice,
  InvoiceFilters,
  InvoiceSummary,
} from './billing-api.service';

const SIZE = 20;

// Comprobantes electrónicos: consulta, XML, envío a Hacienda, anulación (nota de crédito) y refacturación
@Component({
  selector: 'app-billing',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, PagerComponent, DialogComponent],
  templateUrl: './billing.component.html',
  styleUrl: './billing.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class BillingComponent implements OnInit {
  private readonly api = inject(BillingApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly detail = new ApiAction();
  readonly documents = DOCUMENT_LABELS;
  readonly invoiceId = invoiceId; readonly invoiceLabel = invoiceLabel; readonly invoiceMode = invoiceMode;
  readonly size = SIZE;
  readonly humanize = humanize;
  readonly tone = tone;
  readonly items = signal<InvoiceSummary[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly invoice = signal<Invoice | null>(null);
  readonly voiding = signal(false);
  readonly canVoid = computed(() => this.session.can('puedeAnular', 'FACTURACION'));
  readonly canSend = computed(() => this.session.can('puedeEditar', 'FACTURACION'));
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'FACTURACION'));
  filters: InvoiceFilters = { ...EMPTY_INVOICE_FILTERS };
  reason = '';
  private dirty = false;

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    if (this.filters.desde && this.filters.hasta && this.filters.hasta < this.filters.desde)
      return this.list.fail('La fecha "hasta" no puede ser anterior a "desde".');
    await this.list.run(async () => {
      const page = await firstValueFrom(this.api.list(this.filters, this.page(), SIZE));
      this.items.set(page.items);
      this.total.set(page.total);
    });
  }

  search(): void {
    this.page.set(1);
    void this.load();
  }

  clear(): void {
    this.filters = { ...EMPTY_INVOICE_FILTERS };
    this.search();
  }

  paginate(page: number): void {
    this.page.set(page);
    void this.load();
  }

  async open(id: number): Promise<void> {
    this.voiding.set(false);
    this.detail.reset();
    await this.detail.run(async () => this.invoice.set(await firstValueFrom(this.api.get(id))));
  }

  close(): void {
    this.invoice.set(null);
    if (this.dirty) {
      this.dirty = false;
      void this.load();
    }
  }

  async download(response: boolean): Promise<void> {
    const inv = this.invoice();
    if (!inv) return;
    await this.detail.run(async () => {
      const blob = await firstValueFrom(this.api.xml(inv.idFactura, response));
      saveBlob(blob, `${invoiceId(inv)}${response ? '-respuesta' : ''}.xml`);
    });
  }
  print(): void {
    const f = this.invoice(); if (!f) return;
    const win = window.open('', '_blank');
    if (!win) return this.detail.fail('Permite las ventanas emergentes para imprimir el comprobante.');
    win.opener = null;
    win.document.open(); win.document.write(invoiceDocument(f)); win.document.close();
    win.document.getElementById('print-invoice')?.addEventListener('click', () => win.print());
  }

  async send(): Promise<void> {
    const inv = this.invoice();
    if (!inv) return;
    let message = '';
    await this.detail.run(async () => {
      const result = await firstValueFrom(this.api.sendToHacienda(inv.idFactura));
      message = `Simulación tributaria: ${humanize(result.estadoHacienda)}. ${result.mensaje}`;
      this.invoice.set(await firstValueFrom(this.api.get(inv.idFactura)));
      this.dirty = true;
    });
    if (message) this.detail.notice.set(message);
  }

  async confirmVoid(): Promise<void> {
    const inv = this.invoice();
    if (!inv) return;
    if (!this.reason.trim()) return this.detail.fail('Indica el motivo de la anulación.');
    let message = '';
    const ok = await this.detail.run(async () => {
      const nc = await firstValueFrom(this.api.void(inv.idFactura, this.reason.trim()));
      message = `Se emitió la nota de crédito ${nc.consecutivo} por ${new CrcPipe().transform(nc.total)}.`;
      this.invoice.set(await firstValueFrom(this.api.get(inv.idFactura)));
      this.dirty = true;
    });
    if (ok) {
      this.voiding.set(false);
      this.detail.notice.set(message);
    }
  }

  async rebill(): Promise<void> {
    const inv = this.invoice();
    if (!inv) return;
    let message = '';
    await this.detail.run(async () => {
      const fresh = await firstValueFrom(this.api.rebill(inv.idReserva));
      this.dirty = true;
      this.invoice.set(await firstValueFrom(this.api.get(fresh.idFactura)));
      message = `Se emitió el comprobante ${fresh.numeroFactura}.`;
    });
    if (message) this.detail.notice.set(message);
  }

  startVoid(): void {
    this.reason = '';
    this.detail.reset();
    this.voiding.set(true);
  }
}
