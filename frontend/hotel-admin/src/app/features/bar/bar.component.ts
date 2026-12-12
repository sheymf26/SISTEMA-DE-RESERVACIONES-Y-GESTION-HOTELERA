import { integerError, textError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, today } from '../../shared/format';
import { ActiveStay, BarApiService, BarLine, BarPanel, BarProduct, DESTINATIONS } from './bar-api.service';

const REFRESH_MS = 20000;
const DESTINATION_LABELS: Record<string, string> = { RESTAURANTE: 'Mesa', HABITACION: 'Habitación', PISCINA: 'Piscina' };

// Coctelería: el mesero registra bebidas a la cuenta de una estadía; el bartender las prepara por línea
@Component({
  selector: 'app-bar',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, DialogComponent],
  templateUrl: './bar.component.html',
  styleUrl: './bar.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class BarComponent implements OnInit, OnDestroy {
  private readonly api = inject(BarApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly destinations = DESTINATIONS;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly panel = signal<BarPanel | null>(null);
  readonly lines = signal<BarLine[]>([]);
  readonly view = signal<'current' | 'delivered'>('current');
  readonly updated = signal<Date | null>(null);
  readonly ordering = signal(false);
  readonly stock = signal(false);
  readonly stays = signal<ActiveStay[]>([]);
  readonly products = signal<BarProduct[]>([]);
  readonly cart = signal<{ product: BarProduct; cantidad: number }[]>([]);
  readonly cartTotal = computed(() => this.cart().reduce((n, i) => n + i.product.precio * i.cantidad, 0));
  readonly canPrepare = computed(() => this.session.can('puedeEditar', 'COCTELERIA'));
  readonly canOrder = computed(() => this.session.can('puedeCrear', 'COCTELERIA'));
  search = '';
  stay: ActiveStay | null = null;
  destination = 'RESTAURANTE';
  place = '';
  product: number | null = null;
  quantity = 1;
  notes = '';
  private timer?: ReturnType<typeof setInterval>;

  ngOnInit(): void {
    void this.load();
    this.timer = setInterval(() => void this.load(true), REFRESH_MS);
  }

  ngOnDestroy(): void {
    clearInterval(this.timer);
  }

  async load(silent = false): Promise<void> {
    if (silent && (this.list.busy() || this.form.busy() || this.ordering())) return;
    await this.list.run(async () => {
      const delivered = this.view() === 'delivered';
      const [panel, page] = await Promise.all([
        firstValueFrom(this.api.panel()),
        firstValueFrom(delivered ? this.api.lines('ENTREGADO', today()) : this.api.lines()),
      ]);
      this.panel.set(panel);
      this.lines.set(page.items);
      this.updated.set(new Date());
    });
  }

  setView(view: 'current' | 'delivered'): void {
    this.view.set(view);
    void this.load();
  }

  where(line: BarLine): string {
    if (line.destino === 'HABITACION') return `Habitación ${line.habitacion}`;
    const label = DESTINATION_LABELS[line.destino] ?? humanize(line.destino);
    const place = line.ubicacion?.trim() ?? '';
    // "Mesa 5" ya trae la palabra: no se repite
    return place.toLowerCase().startsWith(label.toLowerCase()) ? place : `${label} ${place}`.trim();
  }

  async start(line: BarLine): Promise<void> {
    const ok = await this.list.run(() => firstValueFrom(this.api.start(line.idPedidoDetalle)));
    if (ok) await this.load();
  }

  async ready(line: BarLine): Promise<void> {
    const ok = await this.list.run(() => firstValueFrom(this.api.ready(line.idPedidoDetalle)));
    if (ok) {
      await this.load();
      if (!this.list.error()) this.list.notice.set(`${line.producto} listo para ${this.where(line)}.`);
    }
  }

  // Reportar agotado: saca la bebida del menú (no cambia precio ni existencias)
  async openStock(): Promise<void> {
    this.form.reset();
    this.stock.set(true);
    await this.form.run(async () => this.products.set(await firstValueFrom(this.api.products(false))));
  }

  async soldOut(product: BarProduct): Promise<void> {
    if (!confirm(`¿Reportar ${product.nombre} como agotado? Dejará de ofrecerse hasta que se active en Restaurante.`)) return;
    await this.form.run(async () => {
      await firstValueFrom(this.api.soldOut(product.idProducto));
      this.products.set(await firstValueFrom(this.api.products(false)));
    }, `${product.nombre} se reportó como agotado.`);
  }

  async startOrder(): Promise<void> {
    this.form.reset();
    this.search = '';
    this.stay = null;
    this.stays.set([]);
    this.destination = 'RESTAURANTE';
    this.place = '';
    this.product = null;
    this.quantity = 1;
    this.notes = '';
    this.cart.set([]);
    this.ordering.set(true);
    await this.form.run(async () => {
      const [products, stays] = await Promise.all([
        firstValueFrom(this.api.products(true)),
        firstValueFrom(this.api.stays('')),
      ]);
      this.products.set(products);
      this.stays.set(stays);
    });
  }

  async findStays(): Promise<void> {
    await this.form.run(async () => {
      const found = await firstValueFrom(this.api.stays(this.search.trim()));
      this.stays.set(found);
      if (!found.length) this.form.fail('No hay estadías activas que coincidan. Solo se cobra a huéspedes hospedados.');
    });
  }

  addItem(): void {
    const product = this.products().find((p) => p.idProducto === this.product);
    if (!product) return this.form.fail('Elige un producto disponible.');
    const currentQuantity = this.cart().find(i => i.product.idProducto === product.idProducto)?.cantidad ?? 0;
    const error = integerError(this.quantity, 'Cantidad', 1, 50) ?? integerError(currentQuantity + this.quantity, 'Cantidad total del producto', 1, 50);
    if (error) return this.form.fail(error);
    this.cart.update((items) => {
      const current = items.find((i) => i.product.idProducto === product.idProducto);
      return current
        ? items.map((i) => (i === current ? { ...i, cantidad: i.cantidad + this.quantity } : i))
        : [...items, { product, cantidad: this.quantity }];
    });
    this.product = null;
    this.quantity = 1;
  }

  removeItem(id: number): void {
    this.cart.update((items) => items.filter((i) => i.product.idProducto !== id));
  }

  async submitOrder(): Promise<void> {
    const error = textError(this.notes, 'las notas', 300, false) ?? (this.cart().some(i => integerError(i.cantidad, 'Cantidad', 1, 50)) ? 'Cada cantidad debe ser un entero entre 1 y 50.' : null);
    if (error) return this.form.fail(error);
    if (this.cart().length > 30) return this.form.fail('El pedido admite como máximo 30 productos.');
    if (!this.stay) return this.form.fail('Elige la estadía del huésped.');
    if (this.place.trim().length > 100) return this.form.fail('La ubicación admite como máximo 100 caracteres.');
    if (this.destination !== 'HABITACION' && !this.place.trim())
      return this.form.fail(this.destination === 'RESTAURANTE' ? 'Indica la mesa.' : 'Indica el lugar en la piscina.');
    if (!this.cart().length) return this.form.fail('Agrega al menos una bebida.');
    const ok = await this.form.run(() =>
      firstValueFrom(
        this.api.create({
          idReservaHabitacion: this.stay!.idReservaHabitacion,
          destino: this.destination,
          ubicacion: this.destination === 'HABITACION' ? null : this.place.trim(),
          items: this.cart().map((i) => ({ idProducto: i.product.idProducto, cantidad: i.cantidad })),
          notas: this.notes.trim() || null,
        }),
      ),
    );
    if (ok) {
      this.ordering.set(false);
      this.view.set('current');
      await this.load();
      if (!this.list.error()) this.list.notice.set('Pedido enviado al bar.');
    }
  }
}
