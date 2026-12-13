import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import {
  IonButton, IonContent, IonHeader, IonIcon, IonLabel, IonRefresher, IonRefresherContent, IonSegment,
  IonSegmentButton, IonSpinner, IonTitle, IonToolbar, ViewWillEnter,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { ReservaResumen } from '../../core/api/models';
import { day, money, todayCr } from '../../shared/format';
import { claseReserva, estadoReserva } from '../../shared/labels';
import { TPipe } from '../../core/i18n/t.pipe';

const ACTIVAS = ['PENDIENTE', 'CONFIRMADA', 'CHECKIN'];

@Component({
  selector: 'app-reservas',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonTitle, IonContent, IonSegment, IonSegmentButton, IonLabel,
    IonSpinner, IonButton, IonIcon, IonRefresher, IonRefresherContent],
  templateUrl: './reservas.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservasPage implements ViewWillEnter {
  private readonly api = inject(HotelApiService);
  readonly money = money;
  readonly day = day;
  readonly estadoReserva = estadoReserva;
  readonly claseReserva = claseReserva;

  readonly vista = signal<'proximas' | 'historial'>('proximas');
  readonly reservas = signal<ReservaResumen[]>([]);
  readonly cargando = signal(true);
  readonly error = signal('');

  // Próximas: activas y con salida hoy o después; el resto va al historial
  readonly visibles = computed(() => {
    const hoy = todayCr();
    const proximas = (r: ReservaResumen) => ACTIVAS.includes(r.estado) && r.fechaSalida >= hoy;
    const lista = this.reservas().filter((r) => this.vista() === 'proximas' ? proximas(r) : !proximas(r));
    return this.vista() === 'proximas'
      ? lista.sort((a, b) => a.fechaEntrada.localeCompare(b.fechaEntrada))
      : lista.sort((a, b) => b.fechaEntrada.localeCompare(a.fechaEntrada));
  });

  // Ionic conserva la pestaña: se recarga cada vez que el huésped vuelve a ella
  ionViewWillEnter(): void {
    void this.cargar();
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.error.set('');
    try {
      this.reservas.set((await this.api.misReservas()).items);
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }
}
