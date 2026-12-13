import { ChangeDetectionStrategy, Component, OnInit, inject, signal } from '@angular/core';
import { RouterLink } from '@angular/router';
import {
  IonBackButton, IonButtons, IonContent, IonHeader, IonIcon, IonRefresher, IonRefresherContent, IonSpinner, IonTitle,
  IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { FacturaResumen } from '../../core/api/models';
import { dateTime, money } from '../../shared/format';
import { claseFactura, documento, estadoFactura } from '../../shared/labels';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-facturas',
  imports: [TPipe, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonSpinner, IonIcon,
    IonRefresher, IonRefresherContent],
  template: `
    <ion-header>
      <ion-toolbar>
        <ion-buttons slot="start"><ion-back-button defaultHref="/cuenta" text="" /></ion-buttons>
        <ion-title>{{ 'Mis facturas' | t }}</ion-title>
      </ion-toolbar>
    </ion-header>
    <ion-content class="ion-padding">
      <ion-refresher slot="fixed" (ionRefresh)="cargar($event)"><ion-refresher-content /></ion-refresher>
      <div class="hc-page">
        @if (cargando()) {
          <div class="hc-center"><ion-spinner /></div>
        } @else if (error()) {
          <p class="hc-error" role="alert">{{ error() }}</p>
        } @else {
          @for (f of facturas(); track f.idFactura) {
            <a class="hc-card" [routerLink]="['/factura', f.idFactura]">
              <div class="hc-row">
                <span class="hc-eyebrow">{{ documento(f.tipoDocumento) }}</span>
                <span class="hc-estado" [class]="claseFactura(f.estado)">{{ estadoFactura(f.estado) }}</span>
              </div>
              <h3>{{ f.numeroFactura }}</h3>
              <div class="hc-row">
                <span class="hc-muted">{{ 'Reserva {codigo}' | t: { codigo: f.codigoReserva } }} · {{ dateTime(f.fechaEmision) }}</span>
                <strong>{{ money(f.total) }}</strong>
              </div>
            </a>
          } @empty {
            <div class="hc-empty">
              <ion-icon name="receipt-outline" />
              <p>{{ 'Tus facturas aparecerán aquí después del check-out.' | t }}</p>
            </div>
          }
        }
      </div>
    </ion-content>
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class FacturasPage implements OnInit {
  private readonly api = inject(HotelApiService);
  readonly money = money;
  readonly dateTime = dateTime;
  readonly documento = documento;
  readonly estadoFactura = estadoFactura;
  readonly claseFactura = claseFactura;

  readonly facturas = signal<FacturaResumen[]>([]);
  readonly cargando = signal(true);
  readonly error = signal('');

  ngOnInit(): void {
    void this.cargar();
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.error.set('');
    try {
      this.facturas.set((await this.api.misFacturas()).items);
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }
}
