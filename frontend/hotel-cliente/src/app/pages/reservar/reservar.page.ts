import { ChangeDetectionStrategy, Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonCheckbox, IonContent, IonHeader, IonIcon, IonInput, IonItem, IonSelect,
  IonSelectOption, IonSpinner, IonTextarea, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { DisponibilidadTipo, PerfilFiscal, PoliticaVigente } from '../../core/api/models';
import { day, money, nights } from '../../shared/format';
import { ReservaBorradorService } from './reserva-borrador.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-reservar',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton,
    IonIcon, IonItem, IonInput, IonTextarea, IonCheckbox, IonSelect, IonSelectOption, IonSpinner],
  templateUrl: './reservar.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservarPage {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  readonly borrador = inject(ReservaBorradorService);
  readonly money = money;
  readonly day = day;

  readonly politica = signal<PoliticaVigente | null>(null);
  readonly perfilFiscal = signal<PerfilFiscal | null>(null);
  readonly cargando = signal(true);
  readonly enviando = signal(false);
  readonly error = signal('');

  aceptaPolitica = false;
  codigo = '';
  observaciones = '';
  modalidad: 'NORMAL' | 'ELECTRONICA_SIMULADA' = 'NORMAL';

  readonly noches = computed(() => {
    const b = this.borrador.busqueda();
    return b ? nights(b.entrada, b.salida) : 0;
  });

  // Tipos que todavía tienen habitaciones libres para agregar otra a la misma reserva
  readonly tiposParaAgregar = computed(() =>
    this.borrador.tipos().filter((t) => this.borrador.lineas().filter((l) => l.idTipoHabitacion === t.idTipoHabitacion).length < t.disponibles));

  constructor() {
    void this.cargar();
  }

  async cargar(): Promise<void> {
    try {
      const [politica, perfil] = await Promise.all([this.api.politicaVigente(), this.api.misDatosFiscales()]);
      this.politica.set(politica);
      this.perfilFiscal.set(perfil);
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  agregar(tipo: DisponibilidadTipo): void {
    this.borrador.agregar(tipo);
  }

  async confirmar(): Promise<void> {
    const busqueda = this.borrador.busqueda();
    const politica = this.politica();
    this.error.set('');
    if (!busqueda || !this.borrador.lineas().length) return this.error.set(t('Elige al menos una habitación.'));
    if (!politica) return this.error.set(t('No se pudo cargar la política de cancelación. Intenta de nuevo.'));
    if (!this.aceptaPolitica) return this.error.set(t('Debes aceptar la política de cancelación para reservar.'));
    if (this.modalidad === 'ELECTRONICA_SIMULADA' && !this.perfilFiscal())
      return this.error.set(t('Para factura electrónica primero registra tus datos fiscales.'));

    this.enviando.set(true);
    try {
      const reserva = await this.api.crearReserva({
        fechaEntrada: busqueda.entrada,
        fechaSalida: busqueda.salida,
        habitaciones: this.borrador.lineas().map((l) => ({ idTipoHabitacion: l.idTipoHabitacion, adultos: l.adultos, ninos: l.ninos })),
        codigoDescuento: this.codigo.trim() || null,
        observaciones: this.observaciones.trim() || null,
        versionPoliticaAceptada: politica.version,
        aceptaPolitica: true,
        facturacion: this.modalidad === 'NORMAL'
          ? { modalidad: 'NORMAL' }
          : { modalidad: 'ELECTRONICA_SIMULADA', idPerfilFiscal: this.perfilFiscal()!.idPerfilFiscal },
      });
      this.borrador.limpiar();
      // Directo al pago del anticipo: la reserva se libera si no se paga a tiempo
      await this.router.navigate(['/reserva', reserva.idReserva, 'pagar'], { replaceUrl: true });
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
