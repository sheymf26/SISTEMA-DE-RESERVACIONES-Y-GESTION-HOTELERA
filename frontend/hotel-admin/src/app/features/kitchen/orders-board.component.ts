import { integerError, textError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnDestroy,
  OnInit,
  computed,
  effect,
  inject,
  signal,
  untracked,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, today } from '../../shared/format';
import { ReceptionApiService } from '../reception/reception-api.service';
import { NotificationsApiService } from '../notifications/notifications-api.service';
import {
  Board,
  KitchenApiService,
  MenuProduct,
  Order,
  OrderStatus,
  OrderTracking,
} from './kitchen-api.service';

interface Column {
  status: OrderStatus;
  title: string;
  next?: { status: OrderStatus; label: string };
}

// Etapas que mueve cada tablero (los SP vuelven a exigir COCINA:E o SERVICIO_HABITACION:E)
const COLUMNS: Record<Board, Column[]> = {
  cocina: [
    { status: 'PENDIENTE', title: 'Sin aceptar', next: { status: 'CONFIRMADO', label: 'Aceptar pedido' } },
    { status: 'CONFIRMADO', title: 'Confirmados', next: { status: 'EN_PREPARACION', label: 'Preparar' } },
    { status: 'EN_PREPARACION', title: 'En preparación', next: { status: 'EMPAQUETADO', label: 'Empaquetar' } },
    { status: 'EMPAQUETADO', title: 'Listos para llevar' },
  ],
  servicio: [
    { status: 'EMPAQUETADO', title: 'Por llevar', next: { status: 'EN_CAMINO', label: 'Llevar' } },
    { status: 'EN_CAMINO', title: 'En camino', next: { status: 'ENTREGADO', label: 'Entregado' } },
    { status: 'ENTREGADO', title: 'Entregados hoy' },
  ],
};
const REFRESH_MS = 30000;

interface RoomOption {
  idReservaHabitacion: number;
  label: string;
}

// Tablero de pedidos de cocina o de servicio a la habitación, según la ruta
@Component({
  selector: 'app-orders-board',
  standalone: true,
  imports: [FormsModule, DatePipe, CrcPipe, DialogComponent],
  templateUrl: './orders-board.component.html',
  styleUrl: './orders-board.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class OrdersBoardComponent implements OnInit, OnDestroy {
  readonly notifications = inject(NotificationsApiService);
  private readonly api = inject(KitchenApiService);
  private readonly reception = inject(ReceptionApiService);
  private readonly session = inject(ApiSessionService);
  readonly board: Board =
    inject(ActivatedRoute).snapshot.routeConfig?.path === 'servicio-a-la-habitacion' ? 'servicio' : 'cocina';
  readonly title = this.board === 'cocina' ? 'Cocina' : 'Servicio a la habitación';
  readonly columns = COLUMNS[this.board];
  readonly humanize = humanize;
  readonly tone = tone;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly orders = signal<OrderTracking[]>([]);
  readonly updated = signal<Date | null>(null);
  readonly selected = signal<Order | null>(null);
  readonly cancelling = signal(false);
  readonly creating = signal(false);
  readonly rooms = signal<RoomOption[]>([]);
  readonly products = signal<MenuProduct[]>([]);
  readonly cart = signal<{ product: MenuProduct; cantidad: number }[]>([]);
  readonly cartTotal = computed(() => this.cart().reduce((n, i) => n + i.product.precio * i.cantidad, 0));
  readonly module = this.board === 'cocina' ? 'COCINA' : 'SERVICIO_HABITACION';
  readonly canMove = computed(() => this.session.can('puedeEditar', this.module));
  readonly canCancel = computed(() => this.board === 'cocina' && this.session.can('puedeAnular', 'COCINA'));
  readonly canCreate = computed(() => this.session.can('puedeCrear', this.module));
  readonly destinations = [
    { value: 'RESTAURANTE', label: 'Mesa del restaurante' },
    { value: 'PISCINA', label: 'Piscina' },
    { value: 'HABITACION', label: 'Habitación' },
  ] as const;
  destination: 'HABITACION' | 'RESTAURANTE' | 'PISCINA' = 'RESTAURANTE';
  place = '';
  reason = '';
  room: number | null = null;
  product: number | null = null;
  quantity = 1;
  notes = '';
  private timer?: ReturnType<typeof setInterval>;
  private disposed = false;
  private queued = false;
  private dataGeneration = 0;
  constructor() {
    effect(() => {
      const revision = this.notifications.kitchenRevision();
      if (revision) untracked(() => void this.load(true));
    });
  }

  ngOnInit(): void {
    void this.load();
    this.timer = setInterval(() => void this.load(true), REFRESH_MS);
  }

  ngOnDestroy(): void {
    clearInterval(this.timer);
    this.disposed = true;
  }

  async load(silent = false): Promise<void> {
    if (this.disposed) return;
    if (this.list.busy()) { this.queued = true; return; }
    const generation = this.dataGeneration;
    await this.list.run(async () => {
      const states = this.columns.filter((c) => c.status !== 'ENTREGADO').map((c) => c.status).join(',');
      const requests = [this.allOrders(states)];
      if (this.board === 'servicio')
        requests.push(this.allOrders('ENTREGADO', today()));
      const pages = await Promise.all(requests);
      if (this.disposed) return;
      if (generation !== this.dataGeneration) { this.queued = true; return; }
      this.orders.set([...new Map(pages.flat().map(order => [order.idPedido, order])).values()]);
      this.updated.set(new Date());
    });
    if (this.queued && !this.disposed) { this.queued = false; void this.load(true); }
  }
  private async allOrders(states: string, date: string | null = null): Promise<OrderTracking[]> {
    const first = await firstValueFrom(this.api.orders(this.board, states, date, 1));
    const rows = [...first.items];
    for (let page = 2; rows.length < first.total; page++) {
      if (this.disposed) return [];
      const next = await firstValueFrom(this.api.orders(this.board, states, date, page));
      rows.push(...next.items);
      if (next.items.length === 0) break;
    }
    return rows;
  }

  byStatus(status: OrderStatus): OrderTracking[] {
    return this.orders()
      .filter((o) => o.estado === status)
      .sort((a, b) => a.fechaPedido.localeCompare(b.fechaPedido));
  }

  async advance(order: OrderTracking, status: OrderStatus): Promise<void> {
    await this.form.run(async () => {
      const result = await firstValueFrom(this.api.setStatus(this.board, order.idPedido, status));
      if (this.disposed) return;
      this.dataGeneration++;
      this.orders.update((list) => list.map((o) => (o.idPedido === order.idPedido ? result.seguimiento : o)));
      if (this.selected()?.seguimiento.idPedido === order.idPedido) this.selected.set(result);
    });
    if (this.form.error() && !this.selected()) this.list.fail(this.form.error());
    // Tanto el ganador como quien recibió 409 recuperan inmediatamente el estado confirmado.
    void this.load(true);
  }

  async open(order: OrderTracking): Promise<void> {
    this.cancelling.set(false);
    this.form.reset();
    await this.form.run(async () => this.selected.set(await firstValueFrom(this.api.order(this.board, order.idPedido))));
    if (this.form.error() && !this.selected()) this.list.fail(this.form.error());
  }

  async cancel(): Promise<void> {
    const order = this.selected();
    if (!order) return;
    if (!this.reason.trim()) return this.form.fail('Indica el motivo de la cancelación.');
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(this.api.cancel(order.seguimiento.idPedido, this.reason.trim()));
      if (this.disposed) return;
      this.dataGeneration++;
      this.selected.set(result);
      this.orders.update((list) => list.filter((o) => o.idPedido !== order.seguimiento.idPedido));
    }, 'Pedido cancelado; las existencias se devolvieron al inventario.');
    if (ok) this.cancelling.set(false);
  }

  next(order: OrderTracking) {
    return this.columns.find((c) => c.status === order.estado)?.next;
  }

  // Pedido tomado por teléfono: habitaciones hospedadas (permiso RECEPCION) y productos disponibles
  async startOrder(): Promise<void> {
    this.form.reset();
    this.cart.set([]);
    this.room = null;
    this.product = null;
    this.quantity = 1;
    this.notes = '';
    this.destination = this.board === 'servicio' ? 'RESTAURANTE' : 'HABITACION';
    this.place = '';
    this.creating.set(true);
    if (this.board === 'servicio') {
      // Mesero: menú público y estadías activas (no necesita permisos de cocina ni de recepción)
      await this.form.run(async () => {
        const [menu, stays] = await Promise.all([
          firstValueFrom(this.api.publicMenu()),
          firstValueFrom(this.api.activeStays()),
        ]);
        this.products.set(menu.flatMap((cat) => cat.productos.map((p) => ({
          ...p, idCategoria: cat.idCategoria, categoria: cat.nombre, stock: null, codigoCabys: null, disponible: true,
        }))));
        this.rooms.set(stays.map((s) => ({ idReservaHabitacion: s.idReservaHabitacion, label: `${s.habitacion} · ${s.huesped}` })));
      });
      return;
    }
    await this.form.run(async () => {
      const [products, panel] = await Promise.all([
        firstValueFrom(this.api.products(null)),
        firstValueFrom(this.reception.panel(today())).catch(() => null),
      ]);
      this.products.set(products.filter((p) => p.disponible && (p.stock === null || p.stock > 0)));
      if (!panel) throw new Error('rooms');
      this.rooms.set(
        panel.hospedados.flatMap((s) =>
          s.habitaciones.map((h) => ({
            idReservaHabitacion: h.idReservaHabitacion,
            label: `${h.codigo} · ${s.cliente}`,
          })),
        ),
      );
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
    if (!this.room || !this.cart().length) return this.form.fail('Elige la habitación y al menos un producto.');
    if (this.destination !== 'HABITACION' && !this.place.trim()) return this.form.fail('Indica la mesa o el lugar de entrega.');
    const ok = await this.form.run(() =>
      firstValueFrom(
        this.api.create({
          idReservaHabitacion: this.room!,
          items: this.cart().map((i) => ({ idProducto: i.product.idProducto, cantidad: i.cantidad })),
          notas: this.notes.trim() || null,
          destino: this.destination,
          ubicacion: this.destination === 'HABITACION' ? null : this.place.trim(),
        }, this.board),
      ),
      // El pedido nace en cocina/bar: en servicio solo aparece al quedar empaquetado
      this.board === 'servicio'
        ? 'Pedido registrado. Cocina y bar ya lo ven; aparecerá aquí cuando esté listo para llevar.'
        : 'Pedido registrado.',
    );
    if (ok) {
      this.creating.set(false);
      void this.load();
    }
  }
}
