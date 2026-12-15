import { ChangeDetectionStrategy, Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonInput, IonItem, IonSelect, IonSelectOption, IonSpinner,
  IonTitle, IonToolbar, NavController,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { DatosPerfilFiscal, UnidadTerritorial } from '../../core/api/models';
import { fiscalError, normalizeFiscal } from '../../shared/fiscal';
import { NoticeService } from '../../shared/notice.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

import { OTHER_COUNTRY, PHONE_COUNTRIES } from '../../shared/phone-countries';
import { nombrePais } from '../../shared/campo-telefono.component';

@Component({
  selector: 'app-datos-fiscales',
  imports: [TPipe, FormsModule, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonItem, IonInput, IonSelect,
    IonSelectOption, IonButton, IonSpinner],
  templateUrl: './datos-fiscales.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class DatosFiscalesPage implements OnInit {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  private readonly nav = inject(NavController);

  datos: DatosPerfilFiscal = {
    nombreRazonSocial: '', tipoIdentificacion: 'CEDULA', identificacion: '', codigoActividad: '', provincia: '', canton: '',
    distrito: '', codigoPaisTelefono: '506', telefono: '', correo: '', nombreComercial: '', otrasSenas: '',
  };
  readonly provincias = signal<UnidadTerritorial[]>([]);
  readonly cantones = signal<UnidadTerritorial[]>([]);
  readonly distritos = signal<UnidadTerritorial[]>([]);
  readonly existente = signal(false);
  readonly cargando = signal(true);
  readonly guardando = signal(false);
  readonly error = signal('');

  async ngOnInit(): Promise<void> {
    try {
      const [perfil, provincias] = await Promise.all([this.api.misDatosFiscales(), this.api.territorio()]);
      this.provincias.set(provincias);
      if (perfil) {
        this.existente.set(true);
        this.datos = {
          nombreRazonSocial: perfil.nombreRazonSocial, tipoIdentificacion: perfil.tipoIdentificacion,
          identificacion: perfil.identificacion, codigoActividad: perfil.codigoActividad, provincia: perfil.provincia,
          canton: perfil.canton, distrito: perfil.distrito, codigoPaisTelefono: perfil.codigoPaisTelefono,
          telefono: perfil.telefono, correo: perfil.correo, nombreComercial: perfil.nombreComercial ?? '',
          otrasSenas: perfil.otrasSenas ?? '',
        };
        const [cantones, distritos] = await Promise.all([
          this.api.territorio(perfil.provincia), this.api.territorio(perfil.provincia, perfil.canton)]);
        this.cantones.set(cantones);
        this.distritos.set(distritos);
      }
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  async cambiarProvincia(): Promise<void> {
    this.datos.canton = this.datos.distrito = '';
    this.distritos.set([]);
    this.cantones.set(this.datos.provincia ? await this.api.territorio(this.datos.provincia) : []);
  }

  async cambiarCanton(): Promise<void> {
    this.datos.distrito = '';
    this.distritos.set(this.datos.canton ? await this.api.territorio(this.datos.provincia, this.datos.canton) : []);
  }

  async guardar(): Promise<void> {
    this.error.set('');
    const problema = fiscalError(this.datos);
    if (problema) return this.error.set(problema);
    this.guardando.set(true);
    try {
      await this.api.guardarDatosFiscales(normalizeFiscal(this.datos));
      await this.notice.ok(t('Datos fiscales guardados.'));
      this.nav.back();
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.guardando.set(false);
    }
  }

  // Hacienda pide el código de país aparte: Costa Rica 8 dígitos; otros, de 8 a 20
  readonly codigos = PHONE_COUNTRIES.filter((c) => c.iso !== OTHER_COUNTRY);
  readonly nombrePais = nombrePais;
  codigoConocido(codigo: string): boolean { return this.codigos.some((c) => c.dial === codigo); }
  largoTelefono(): number { return this.datos.codigoPaisTelefono === '506' ? 8 : 20; }
  recortarTelefono(): void { this.datos.telefono = (this.datos.telefono ?? '').slice(0, this.largoTelefono()); }
  escribirTelefono(ev: CustomEvent): void {
    const limpio = String((ev.detail as { value?: string | null }).value ?? '').replace(/\D/g, '').slice(0, this.largoTelefono());
    this.datos.telefono = limpio;
    (ev.target as HTMLIonInputElement).value = limpio;
  }
}
