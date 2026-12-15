import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonInput, IonItem, IonRadio, IonRadioGroup,
  IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { ReservaDetalle } from '../../core/api/models';
import { errorTarjeta, formatearNumero, formatearVencimiento, largoCvv, leerVencimiento, marca, soloDigitos } from '../../shared/card';
import { day, money } from '../../shared/format';
import { NoticeService } from '../../shared/notice.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

type Opcion = 'ANTICIPO' | 'TOTAL' | 'OTRO';

@Component({
  selector: 'app-pagar',
  imports: [TPipe, FormsModule, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonButton, IonIcon,
    IonItem, IonInput, IonRadioGroup, IonRadio, IonSpinner],
  templateUrl: './pagar.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PagarPage implements OnInit, OnDestroy {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  private readonly notice = inject(NoticeService);
  readonly money = money;
  readonly day = day;

  readonly id = input.required<string>();
  readonly reserva = signal<ReservaDetalle | null>(null);
  readonly cargando = signal(true);
  readonly enviando = signal(false);
  readonly error = signal('');
  readonly ahora = signal(Date.now());
  private reloj?: ReturnType<typeof setInterval>;

  opcion: Opcion = 'ANTICIPO';
  otroMonto: number | null = null;
  titular = '';
  numero = '';
  vence = '';
  cvv = '';

  readonly marcaActual = signal<string | null>(null);
  // 3 dígitos (Visa/Mastercard) o 4 (American Express)
  readonly maxCvv = computed(() => (this.marcaActual() === 'AMEX' ? 4 : 3));

  // Minutos que quedan para pagar el anticipo antes de que la habitación se libere
  readonly minutosRestantes = computed(() => {
    const r = this.reserva();
    if (!r?.fechaExpiracion || r.estado !== 'PENDIENTE') return null;
    // La API la manda en hora del servidor (Costa Rica), igual que el teléfono del huésped
    const vence = Date.parse(r.fechaExpiracion);
    return Math.max(0, Math.ceil((vence - this.ahora()) / 60000));
  });

  ngOnInit(): void {
    void this.cargar();
    this.reloj = setInterval(() => this.ahora.set(Date.now()), 15000);
  }

  ngOnDestroy(): void {
    clearInterval(this.reloj);
  }

  async cargar(): Promise<void> {
    try {
      const r = await this.api.reserva(Number(this.id()));
      this.reserva.set(r);
      this.opcion = r.saldoAnticipo > 0 ? 'ANTICIPO' : 'TOTAL';
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  monto(): number {
    const r = this.reserva();
    if (!r) return 0;
    if (this.opcion === 'ANTICIPO') return r.saldoAnticipo;
    if (this.opcion === 'TOTAL') return r.saldoTotal;
    return Math.round((Number(this.otroMonto) || 0) * 100) / 100;
  }

  alEscribirNumero(valor: string | null | undefined): void {
    this.numero = formatearNumero(valor ?? '');
    this.marcaActual.set(marca(this.numero));
    this.cvv = soloDigitos(this.cvv).slice(0, largoCvv(this.numero));
  }

  alEscribirCvv(valor: string | null | undefined): void {
    this.cvv = soloDigitos(valor ?? '').slice(0, this.maxCvv());
  }

  alEscribirVence(valor: string | null | undefined): void {
    this.vence = formatearVencimiento(valor ?? '');
  }

  async pagar(): Promise<void> {
    const r = this.reserva();
    if (!r) return;
    this.error.set('');
    const monto = this.monto();
    if (monto <= 0) return this.error.set(t('Indica el monto a pagar.'));
    if (monto > r.saldoTotal) return this.error.set(`El monto no puede superar el saldo de ${money(r.saldoTotal)}.`);
    const problema = errorTarjeta(this.titular, this.numero, this.vence, this.cvv);
    if (problema) return this.error.set(problema);
    const [mes, anio] = leerVencimiento(this.vence)!;

    this.enviando.set(true);
    try {
      const actualizada = await this.api.pagar(r.idReserva, {
        monto, titular: this.titular.trim(), numeroTarjeta: soloDigitos(this.numero),
        mesVencimiento: mes, anioVencimiento: anio, cvv: soloDigitos(this.cvv),
      });
      // Los datos de la tarjeta no se conservan en la pantalla
      this.numero = this.cvv = this.vence = '';
      await this.notice.ok(actualizada.estado === 'CONFIRMADA' && r.estado === 'PENDIENTE'
        ? t('¡Pago aprobado! Tu reserva está confirmada.')
        : t('Pago aprobado.'));
      await this.router.navigate(['/reserva', r.idReserva], { replaceUrl: true });
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
