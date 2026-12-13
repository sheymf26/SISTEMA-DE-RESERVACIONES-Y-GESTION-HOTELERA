import { ChangeDetectionStrategy, Component, OnInit, inject, input, signal } from '@angular/core';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { FacturaDetalle } from '../../core/api/models';
import { dateTime, money } from '../../shared/format';
import { claseFactura, documento, estadoFactura } from '../../shared/labels';
import { NoticeService } from '../../shared/notice.service';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-factura-detalle',
  imports: [TPipe, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton, IonIcon, IonSpinner],
  template: `
    <ion-header>
      <ion-toolbar>
        <ion-buttons slot="start"><ion-back-button defaultHref="/facturas" text="" /></ion-buttons>
        <ion-title>{{ 'Comprobante' | t }}</ion-title>
      </ion-toolbar>
    </ion-header>
    <ion-content class="ion-padding">
      <div class="hc-page">
        @if (cargando()) {
          <div class="hc-center"><ion-spinner /></div>
        } @else if (factura(); as f) {
          <section class="hc-card">
            <div class="hc-row">
              <span class="hc-eyebrow">{{ documento(f.tipoDocumento) }}</span>
              <span class="hc-estado" [class]="claseFactura(f.estado)">{{ estadoFactura(f.estado) }}</span>
            </div>
            <h2>{{ f.numeroFactura }}</h2>
            <p class="hc-muted">{{ 'Emitida {fecha}' | t: { fecha: dateTime(f.fechaEmision) } }} · {{ 'Reserva {codigo}' | t: { codigo: f.codigoReserva } }}</p>
            <p class="hc-muted">{{ 'A nombre de {nombre} ({id})' | t: { nombre: f.receptorNombre, id: f.receptorIdentificacion } }}</p>
            <p class="hc-muted clave">{{ 'Clave:' | t }} {{ f.clave }}</p>
          </section>

          <h2 class="hc-section-title">{{ 'Detalle' | t }}</h2>
          <section class="hc-card">
            @for (l of f.lineas; track l.numeroLinea) {
              <div class="hc-row"><span>{{ l.cantidad }} × {{ l.descripcion }}</span><span>{{ money(l.totalLinea) }}</span></div>
            }
            <div class="hc-row total"><span>{{ 'Subtotal' | t }}</span><span>{{ money(f.subtotal) }}</span></div>
            @if (f.descuento > 0) { <div class="hc-row"><span>{{ 'Descuento' | t }}</span><span>−{{ money(f.descuento) }}</span></div> }
            <div class="hc-row"><span>{{ 'Impuestos' | t }}</span><span>{{ money(f.impuesto) }}</span></div>
            <div class="hc-row total"><span>{{ 'Total' | t }}</span><span>{{ money(f.total) }}</span></div>
          </section>

          <p class="hc-info">{{ 'Comprobante electrónico simulado: Hacienda {estado}.' | t: { estado: (f.estadoHacienda.toLowerCase() | t) } }}</p>

          @if (f.tieneXml) {
            <ion-button expand="block" fill="outline" [disabled]="descargando()" (click)="descargarXml(f)">
              <ion-icon slot="start" name="download-outline" /> {{ 'Descargar XML' | t }}
            </ion-button>
          }
        } @else {
          <p class="hc-error" role="alert">{{ error() }}</p>
        }
      </div>
    </ion-content>
  `,
  styles: '.clave { word-break: break-all; font-size: 0.78rem; }',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class FacturaDetallePage implements OnInit {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly money = money;
  readonly dateTime = dateTime;
  readonly documento = documento;
  readonly estadoFactura = estadoFactura;
  readonly claseFactura = claseFactura;

  readonly id = input.required<string>();
  readonly factura = signal<FacturaDetalle | null>(null);
  readonly cargando = signal(true);
  readonly descargando = signal(false);
  readonly error = signal('');

  async ngOnInit(): Promise<void> {
    try {
      this.factura.set(await this.api.factura(Number(this.id())));
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  async descargarXml(f: FacturaDetalle): Promise<void> {
    this.descargando.set(true);
    try {
      const url = URL.createObjectURL(await this.api.facturaXml(f.idFactura));
      const a = document.createElement('a');
      a.href = url;
      a.download = `${f.clave || f.numeroFactura}.xml`;
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.descargando.set(false);
    }
  }
}
