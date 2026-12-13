import { ChangeDetectionStrategy, Component, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonInput, IonItem, IonRefresher,
  IonRefresherContent, IonSelect, IonSelectOption, IonSpinner, IonTitle, IonToolbar, ViewWillEnter,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { ReservaDetalle } from '../../core/api/models';
import { dateTime, day, money } from '../../shared/format';
import { claseReserva, estadoReserva, movimiento } from '../../shared/labels';
import { NoticeService } from '../../shared/notice.service';
import { VehiculosReservaComponent } from './vehiculos-reserva.component';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-reserva-detalle',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton,
    IonIcon, IonItem, IonInput, IonSelect, IonSelectOption, IonSpinner, IonRefresher, IonRefresherContent, VehiculosReservaComponent],
  templateUrl: './reserva-detalle.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservaDetallePage implements ViewWillEnter {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly money = money;
  readonly day = day;
  readonly dateTime = dateTime;
  readonly movimiento = movimiento;
  readonly estadoReserva = estadoReserva;
  readonly claseReserva = claseReserva;

  readonly id = input.required<string>();
  readonly reserva = signal<ReservaDetalle | null>(null);
  readonly cargando = signal(true);
  readonly trabajando = signal(false);
  readonly error = signal('');
  codigo = '';
  metodoReembolso = 'TARJETA';

  readonly abierta = computed(() => ['PENDIENTE', 'CONFIRMADA'].includes(this.reserva()?.estado ?? ''));
  readonly vigente = computed(() => ['PENDIENTE', 'CONFIRMADA', 'CHECKIN'].includes(this.reserva()?.estado ?? ''));
  readonly puedePagar = computed(() => {
    const r = this.reserva();
    return !!r && r.saldoTotal > 0 && ['PENDIENTE', 'CONFIRMADA', 'CHECKIN'].includes(r.estado);
  });
  readonly pagosValidos = computed(() => (this.reserva()?.pagos ?? []).filter((p) => !p.anulado));

  ionViewWillEnter(): void {
    void this.cargar();
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.error.set('');
    try {
      this.reserva.set(await this.api.reserva(Number(this.id())));
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }

  async aplicarCodigo(): Promise<void> {
    const r = this.reserva();
    if (!r || !this.codigo.trim()) return;
    this.trabajando.set(true);
    try {
      this.reserva.set(await this.api.aplicarCodigo(r.idReserva, this.codigo.trim().toUpperCase()));
      this.codigo = '';
      await this.notice.ok(t('Código aplicado.'));
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(false);
    }
  }

  // Primero se muestra cuánto se retiene y cuánto se devuelve según la política; luego se pide el motivo
  async cancelar(): Promise<void> {
    const r = this.reserva();
    if (!r) return;
    this.trabajando.set(true);
    try {
      const calculo = await this.api.simularCancelacion(r.idReserva);
      const detalle = calculo.montoPagado > 0
        ? t('Según la política se retiene el {pct} % ({retenido}) y se te devolverían {devuelto}.', { pct: calculo.porcentajeAplicado, retenido: money(calculo.montoRetenido), devuelto: money(calculo.montoReembolso) })
        : t('No has realizado pagos, así que no hay cargos por cancelar.');
      const motivo = await this.notice.prompt(t('Cancelar reserva'), detalle, t('Cuéntanos el motivo de la cancelación'), t('Cancelar reserva'));
      if (motivo === null) return;
      if (motivo.length < 3) {
        await this.notice.error(t('Indica el motivo de la cancelación.'));
        return;
      }
      await this.api.cancelar(r.idReserva, motivo, this.metodoReembolso);
      await this.notice.ok(t('Tu reserva fue cancelada.'));
      await this.cargar();
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(false);
    }
  }
}
