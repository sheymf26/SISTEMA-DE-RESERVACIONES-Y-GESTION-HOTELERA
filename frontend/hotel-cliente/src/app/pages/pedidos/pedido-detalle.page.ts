import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, inject, input, signal } from '@angular/core';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonProgressBar, IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { PedidoDetalle } from '../../core/api/models';
import { dateTime, money } from '../../shared/format';
import { clasePedido, destino, estadoPedido } from '../../shared/labels';
import { NoticeService } from '../../shared/notice.service';

@Component({
  selector: 'app-pedido-detalle',
  imports: [IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton, IonSpinner, IonProgressBar],
  templateUrl: './pedido-detalle.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PedidoDetallePage implements OnInit, OnDestroy {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly money = money;
  readonly dateTime = dateTime;
  readonly estadoPedido = estadoPedido;
  readonly clasePedido = clasePedido;
  readonly destino = destino;

  readonly id = input.required<string>();
  readonly pedido = signal<PedidoDetalle | null>(null);
  readonly cargando = signal(true);
  readonly cancelando = signal(false);
  readonly error = signal('');
  private refresco?: ReturnType<typeof setInterval>;

  ngOnInit(): void {
    void this.cargar();
    this.refresco = setInterval(() => void this.cargar(), 20000);
  }

  ngOnDestroy(): void {
    clearInterval(this.refresco);
  }

  async cargar(): Promise<void> {
    try {
      this.pedido.set(await this.api.pedido(Number(this.id())));
      this.error.set('');
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  // Solo mientras la cocina no lo haya empezado a preparar (lo decide la BD)
  async cancelar(): Promise<void> {
    const p = this.pedido();
    if (!p) return;
    const motivo = await this.notice.prompt('Cancelar pedido', 'No se te cobrará este pedido.', 'Motivo (opcional)', 'Cancelar pedido');
    if (motivo === null) return;
    this.cancelando.set(true);
    try {
      this.pedido.set(await this.api.cancelarPedido(p.seguimiento.idPedido, motivo || 'Cancelado por el huésped desde la app'));
      await this.notice.ok('Pedido cancelado.');
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.cancelando.set(false);
    }
  }
}
