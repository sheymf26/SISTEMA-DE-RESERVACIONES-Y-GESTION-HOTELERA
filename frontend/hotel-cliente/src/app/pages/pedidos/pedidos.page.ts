import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import {
  IonButton, IonContent, IonFooter, IonHeader, IonIcon, IonInput, IonItem, IonLabel, IonProgressBar, IonRefresher,
  IonRefresherContent, IonSegment, IonSegmentButton, IonSelect, IonSelectOption, IonSpinner, IonTextarea, IonTitle,
  IonToolbar, ViewDidLeave, ViewWillEnter,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { CategoriaMenu, DestinoPedido, HabitacionEstadia, ProductoMenu, SeguimientoPedido } from '../../core/api/models';
import { dateTime, money } from '../../shared/format';
import { clasePedido, destino, estadoPedido } from '../../shared/labels';
import { NoticeService } from '../../shared/notice.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-pedidos',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonTitle, IonContent, IonFooter, IonButton, IonIcon, IonItem, IonInput,
    IonTextarea, IonSelect, IonSelectOption, IonSegment, IonSegmentButton, IonLabel, IonSpinner, IonProgressBar,
    IonRefresher, IonRefresherContent],
  templateUrl: './pedidos.page.html',
  styleUrl: './pedidos.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PedidosPage implements ViewWillEnter, ViewDidLeave {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly money = money;
  readonly dateTime = dateTime;
  readonly estadoPedido = estadoPedido;
  readonly clasePedido = clasePedido;
  readonly destinoTexto = destino;

  readonly habitaciones = signal<HabitacionEstadia[]>([]);
  readonly menu = signal<CategoriaMenu[]>([]);
  readonly pedidos = signal<SeguimientoPedido[]>([]);
  readonly cargando = signal(true);
  readonly enviando = signal(false);
  readonly error = signal('');
  readonly carrito = signal<Map<number, number>>(new Map());

  idReservaHabitacion: number | null = null;
  destino: DestinoPedido = 'HABITACION';
  ubicacion = '';
  notas = '';
  private refresco?: ReturnType<typeof setInterval>;

  private readonly productos = computed(() => new Map(this.menu().flatMap((c) => c.productos).map((p) => [p.idProducto, p])));
  readonly lineas = computed(() => [...this.carrito()].map(([id, cantidad]) => ({ producto: this.productos().get(id)!, cantidad }))
    .filter((l) => l.producto));
  readonly subtotal = computed(() => this.lineas().reduce((s, l) => s + l.producto.precio * l.cantidad, 0));
  readonly articulos = computed(() => this.lineas().reduce((s, l) => s + l.cantidad, 0));

  // Al entrar se recarga todo; mientras la pestaña está abierta, el seguimiento se actualiza cada 20 s
  ionViewWillEnter(): void {
    void this.cargar();
    this.refresco = setInterval(() => void this.actualizarPedidos(), 20000);
  }

  ionViewDidLeave(): void {
    clearInterval(this.refresco);
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.error.set('');
    try {
      const [habitaciones, pedidos] = await Promise.all([this.api.habitacionesEstadia(), this.api.misPedidos(false)]);
      this.habitaciones.set(habitaciones);
      this.pedidos.set(pedidos.items);
      if (!habitaciones.some((h) => h.idReservaHabitacion === this.idReservaHabitacion))
        this.idReservaHabitacion = habitaciones[0]?.idReservaHabitacion ?? null;
      // El menú solo hace falta si hay una estadía en curso
      if (habitaciones.length) this.menu.set(await this.api.menu());
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }

  private async actualizarPedidos(): Promise<void> {
    try {
      this.pedidos.set((await this.api.misPedidos(false)).items);
    } catch {
      // Se reintenta en el siguiente ciclo
    }
  }

  cantidad(p: ProductoMenu): number {
    return this.carrito().get(p.idProducto) ?? 0;
  }

  cambiar(p: ProductoMenu, delta: number): void {
    const mapa = new Map(this.carrito());
    const nueva = Math.min(50, Math.max(0, (mapa.get(p.idProducto) ?? 0) + delta));
    if (nueva === 0) mapa.delete(p.idProducto); else mapa.set(p.idProducto, nueva);
    this.carrito.set(mapa);
  }

  async enviar(): Promise<void> {
    if (!this.idReservaHabitacion || !this.lineas().length) return;
    if (this.destino !== 'HABITACION' && !this.ubicacion.trim()) {
      await this.notice.error(t(this.destino === 'PISCINA' ? 'Indica dónde estás en la piscina.' : 'Indica tu mesa en el restaurante.'));
      return;
    }
    this.enviando.set(true);
    try {
      const pedido = await this.api.crearPedido({
        idReservaHabitacion: this.idReservaHabitacion,
        items: this.lineas().map((l) => ({ idProducto: l.producto.idProducto, cantidad: l.cantidad })),
        notas: this.notas.trim() || null,
        destino: this.destino,
        ubicacion: this.destino === 'HABITACION' ? null : this.ubicacion.trim(),
      });
      this.carrito.set(new Map());
      this.notas = '';
      await this.notice.ok(t('Pedido enviado. Total {total}.', { total: money(pedido.seguimiento.total) }));
      await this.actualizarPedidos();
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }

  verCarrito(): void {
    document.getElementById('carrito')?.scrollIntoView({ behavior: 'smooth', block: 'center' });
  }

  activo(p: SeguimientoPedido): boolean {
    return p.estado !== 'ENTREGADO' && p.estado !== 'CANCELADO';
  }
}
