import { ChangeDetectionStrategy, Component, OnInit, inject, input, signal } from '@angular/core';
import { Router } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { DisponibilidadTipo } from '../../core/api/models';
import { day, money, nights } from '../../shared/format';
import { ReservaBorradorService } from './reserva-borrador.service';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-disponibilidad',
  imports: [TPipe, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton, IonIcon, IonSpinner],
  templateUrl: './disponibilidad.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class DisponibilidadPage implements OnInit {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  private readonly borrador = inject(ReservaBorradorService);
  readonly money = money;
  readonly day = day;

  // Llegan por la URL: /disponibilidad?entrada=...&salida=...&personas=...
  readonly entrada = input('', { transform: (v: string | undefined) => v ?? '' });
  readonly salida = input('', { transform: (v: string | undefined) => v ?? '' });
  readonly personas = input('2', { transform: (v: string | undefined) => v ?? '2' });

  readonly tipos = signal<DisponibilidadTipo[]>([]);
  readonly cargando = signal(true);
  readonly error = signal('');

  get noches(): number { return nights(this.entrada(), this.salida()); }

  ngOnInit(): void {
    void this.cargar();
  }

  async cargar(): Promise<void> {
    this.cargando.set(true);
    this.error.set('');
    try {
      this.tipos.set(await this.api.disponibilidad(this.entrada(), this.salida(), Number(this.personas()) || 1));
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  elegir(tipo: DisponibilidadTipo): void {
    this.borrador.iniciar(
      { entrada: this.entrada(), salida: this.salida(), personas: Number(this.personas()) || 1 }, this.tipos(), tipo);
    void this.router.navigate(['/reservar']);
  }
}
