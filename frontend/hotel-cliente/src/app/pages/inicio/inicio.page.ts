import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import {
  IonButton, IonContent, IonHeader, IonIcon, IonInput, IonItem, IonRefresher, IonRefresherContent, IonSelect,
  IonSelectOption, IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { TipoHabitacionPublico } from '../../core/api/models';
import { SessionService } from '../../core/session/session.service';
import { addDays, money, nights, todayCr } from '../../shared/format';

@Component({
  selector: 'app-inicio',
  imports: [FormsModule, RouterLink, IonHeader, IonToolbar, IonTitle, IonContent, IonButton, IonIcon, IonInput, IonItem,
    IonSelect, IonSelectOption, IonSpinner, IonRefresher, IonRefresherContent],
  templateUrl: './inicio.page.html',
  styleUrl: './inicio.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class InicioPage {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  readonly session = inject(SessionService);
  readonly money = money;

  readonly hoy = todayCr();
  entrada = todayCr(1);
  salida = todayCr(2);
  personas = 2;
  readonly opcionesPersonas = [1, 2, 3, 4, 5, 6, 7, 8];
  readonly error = signal('');

  readonly tipos = signal<TipoHabitacionPublico[]>([]);
  readonly cargando = signal(true);
  readonly errorCatalogo = signal('');

  constructor() {
    void this.cargar();
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.errorCatalogo.set('');
    try {
      this.tipos.set(await this.api.tiposHabitacion());
    } catch (e) {
      this.errorCatalogo.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }

  // La salida siempre después de la entrada
  ajustarSalida(): void {
    if (!this.salida || this.salida <= this.entrada) this.salida = addDays(this.entrada, 1);
  }

  buscar(): void {
    this.error.set('');
    if (!this.entrada || !this.salida) return this.error.set('Indica las fechas de entrada y salida.');
    if (this.entrada < this.hoy) return this.error.set('La entrada no puede ser antes de hoy.');
    if (nights(this.entrada, this.salida) < 1) return this.error.set('La salida debe ser después de la entrada.');
    void this.router.navigate(['/disponibilidad'], {
      queryParams: { entrada: this.entrada, salida: this.salida, personas: this.personas },
    });
  }

  capacidad(t: TipoHabitacionPublico): string {
    return t.capacidadBase === t.capacidadMaxima ? `${t.capacidadMaxima} personas` : `${t.capacidadBase} a ${t.capacidadMaxima} personas`;
  }
}
