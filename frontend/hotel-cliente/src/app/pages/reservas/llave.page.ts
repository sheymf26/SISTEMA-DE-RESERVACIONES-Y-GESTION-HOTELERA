import { ChangeDetectionStrategy, Component, inject, input, signal } from '@angular/core';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonRefresher, IonRefresherContent, IonSpinner,
  IonTitle, IonToolbar, ViewWillEnter,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { LlaveHabitacion } from '../../core/api/models';
import { conservarSolo, guardarLlave, olvidarLlave, tokenLlave } from '../../core/session/llaves-guardadas';
import { dateTime, day } from '../../shared/format';
import { NoticeService } from '../../shared/notice.service';
import { qrSvg } from '../../shared/qr';

interface VistaLlave extends LlaveHabitacion {
  // QR listo para mostrar: solo si este teléfono tiene el token de la llave vigente
  qr: { lado: number; trazo: string } | null;
}

// Llave digital del titular: el QR se acerca al lector de la puerta, que lo valida con la misma regla
// que las tarjetas físicas (hab.sp_ValidarAcceso). Recepción la ve y puede revocarla
@Component({
  selector: 'app-llave',
  imports: [IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton, IonIcon, IonSpinner,
    IonRefresher, IonRefresherContent],
  templateUrl: './llave.page.html',
  styleUrl: './llave.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LlavePage implements ViewWillEnter {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly day = day;
  readonly dateTime = dateTime;

  readonly id = input.required<string>();
  readonly llaves = signal<VistaLlave[]>([]);
  readonly cargando = signal(true);
  readonly trabajando = signal<number | null>(null);
  readonly error = signal('');

  ionViewWillEnter(): void {
    void this.cargar();
  }

  async cargar(evento?: CustomEvent): Promise<void> {
    this.error.set('');
    try {
      const lista = await this.api.llaves(Number(this.id()));
      conservarSolo(lista.flatMap((l) => (l.idTarjeta ? [l.idTarjeta] : [])));
      this.llaves.set(lista.map((l) => this.vista(l)));
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
      await (evento?.target as HTMLIonRefresherElement | undefined)?.complete();
    }
  }

  // Si la llave ya estaba activa en otro teléfono, se avisa: emitir otra deja la anterior sin acceso
  async activar(l: VistaLlave): Promise<void> {
    if (l.idTarjeta && !(await this.notice.confirm('Activar en este teléfono',
      'Tu llave está activa en otro teléfono. Si la activas aquí, la anterior dejará de abrir la puerta.', 'Activar aquí'))) return;
    this.trabajando.set(l.idReservaHabitacion);
    try {
      const nueva = await this.api.emitirLlave(Number(this.id()), l.idReservaHabitacion);
      if (l.idTarjeta) olvidarLlave(l.idTarjeta);
      guardarLlave(nueva.idTarjeta, nueva.token, nueva.validaHasta);
      await this.notice.ok(`Llave de la habitación ${nueva.habitacion} activada.`);
      await this.cargar();
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(null);
    }
  }

  async desactivar(l: VistaLlave): Promise<void> {
    if (!l.idTarjeta || !(await this.notice.confirm('Desactivar llave',
      `La llave de la habitación ${l.habitacion} dejará de abrir la puerta. Podrás activarla de nuevo cuando quieras.`, 'Desactivar'))) return;
    this.trabajando.set(l.idReservaHabitacion);
    try {
      await this.api.revocarLlave(Number(this.id()), l.idTarjeta);
      olvidarLlave(l.idTarjeta);
      await this.notice.ok('Llave desactivada.');
      await this.cargar();
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(null);
    }
  }

  private vista(l: LlaveHabitacion): VistaLlave {
    const token = l.idTarjeta ? tokenLlave(l.idTarjeta) : null;
    return { ...l, qr: token ? qrSvg(token) : null };
  }
}
