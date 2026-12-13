import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import {
  IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonInput, IonItem, IonRefresher, IonRefresherContent, IonSelect,
  IonSelectOption, IonSpinner, IonTitle, IonToolbar, ViewWillEnter,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { cambiarIdioma, idioma, t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { ReservaResumen, TipoHabitacionPublico } from '../../core/api/models';
import { SessionService } from '../../core/session/session.service';
import { addDays, day, money, nights, todayCr } from '../../shared/format';

@Component({
  selector: 'app-inicio',
  imports: [FormsModule, RouterLink, TPipe, IonHeader, IonButtons, IonToolbar, IonTitle, IonContent, IonButton, IonIcon, IonInput, IonItem,
    IonSelect, IonSelectOption, IonSpinner, IonRefresher, IonRefresherContent],
  templateUrl: './inicio.page.html',
  styleUrl: './inicio.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class InicioPage implements ViewWillEnter {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  readonly session = inject(SessionService);
  readonly money = money;
  readonly day = day;
  readonly idioma = idioma;

  readonly hoy = todayCr();
  entrada = todayCr(1);
  salida = todayCr(2);
  personas = 2;
  readonly opcionesPersonas = [1, 2, 3, 4, 5, 6, 7, 8];
  readonly error = signal('');

  readonly tipos = signal<TipoHabitacionPublico[]>([]);
  readonly cargando = signal(true);
  readonly errorCatalogo = signal('');
  // Estadía en curso: accesos directos a la llave y a los pedidos
  readonly estadia = signal<ReservaResumen | null>(null);

  constructor() {
    void this.cargar();
  }

  ionViewWillEnter(): void {
    void this.cargarEstadia();
  }

  async cargarEstadia(): Promise<void> {
    if (!this.session.autenticado()) return this.estadia.set(null);
    try {
      this.estadia.set((await this.api.misReservas(1, 'CHECKIN')).items[0] ?? null);
    } catch {
      this.estadia.set(null); // el acceso directo es opcional: la pestaña Reservas muestra el error
    }
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.errorCatalogo.set('');
    if (evento) void this.cargarEstadia();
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
    if (!this.entrada || !this.salida) return this.error.set(t('Indica las fechas de entrada y salida.'));
    if (this.entrada < this.hoy) return this.error.set(t('La entrada no puede ser antes de hoy.'));
    if (nights(this.entrada, this.salida) < 1) return this.error.set(t('La salida debe ser después de la entrada.'));
    void this.router.navigate(['/disponibilidad'], {
      queryParams: { entrada: this.entrada, salida: this.salida, personas: this.personas },
    });
  }

  capacidad(tipo: TipoHabitacionPublico): string {
    return tipo.capacidadBase === tipo.capacidadMaxima
      ? t('{n} personas', { n: tipo.capacidadMaxima })
      : t('{min} a {max} personas', { min: tipo.capacidadBase, max: tipo.capacidadMaxima });
  }

  alternarIdioma(): void {
    cambiarIdioma(idioma() === 'es' ? 'en' : 'es');
  }
}
