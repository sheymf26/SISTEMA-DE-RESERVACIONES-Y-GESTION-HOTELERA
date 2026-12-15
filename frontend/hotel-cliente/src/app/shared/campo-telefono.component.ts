import { ChangeDetectionStrategy, Component, computed, forwardRef, input, signal } from '@angular/core';
import { ControlValueAccessor, NG_VALUE_ACCESSOR } from '@angular/forms';
import { IonInput, IonItem, IonSelect, IonSelectOption } from '@ionic/angular';
import { idioma, t } from '../core/i18n/idioma';
import { TPipe } from '../core/i18n/t.pipe';
import {
  PHONE_COUNTRIES, PhoneCountry, buildPhone, cleanPhoneNumber, displayPhoneNumber, parsePhone, phoneCountry, phoneLengthProblem,
} from './phone-countries';

export function nombrePais(c: PhoneCountry): string {
  return idioma() === 'en' ? c.nameEn : c.name;
}

function digitos(c: PhoneCountry): string {
  return c.min === c.max ? t('{n} dígitos', { n: c.min }) : t('de {min} a {max} dígitos', { min: c.min, max: c.max });
}

// null si el teléfono está vacío o tiene los dígitos que pide su país
export function errorTelefono(valor: string | null | undefined): string | null {
  const pais = phoneLengthProblem(valor);
  return pais ? t('El teléfono de {pais} debe tener {digitos}.', { pais: nombrePais(pais), digitos: digitos(pais) }) : null;
}

// Teléfono con selector de código de país (Costa Rica +506 por defecto). Se usa con [(ngModel)]
@Component({
  selector: 'app-campo-telefono',
  imports: [TPipe, IonItem, IonInput, IonSelect, IonSelectOption],
  changeDetection: ChangeDetectionStrategy.OnPush,
  providers: [{ provide: NG_VALUE_ACCESSOR, useExisting: forwardRef(() => CampoTelefonoComponent), multi: true }],
  template: `
    <div class="fila telefono">
      <ion-item lines="none">
        <ion-select [label]="'País' | t" labelPlacement="stacked" interface="popover" [interfaceOptions]="{ size: 'auto' }" [value]="iso()"
          [selectedText]="pais().dial ? '+' + pais().dial : '+'" [disabled]="deshabilitado()" (ionChange)="elegirPais($event.detail.value)">
          @for (c of paises; track c.iso) {
            <ion-select-option [value]="c.iso">{{ c.dial ? '+' + c.dial : '+' }} {{ nombre(c) }}</ion-select-option>
          }
        </ion-select>
      </ion-item>
      <ion-item lines="none">
        <ion-input [label]="etiqueta() | t" labelPlacement="stacked" type="tel" inputmode="tel" autocomplete="tel-national"
          [value]="mostrado()" [maxlength]="largoMaximo()" [placeholder]="ayuda()" [disabled]="deshabilitado()"
          (ionInput)="escribir($event)" (ionBlur)="alTocar()" />
      </ion-item>
    </div>
  `,
})
export class CampoTelefonoComponent implements ControlValueAccessor {
  readonly etiqueta = input('Teléfono');
  readonly paises = PHONE_COUNTRIES;
  readonly iso = signal('CR');
  readonly numero = signal('');
  readonly deshabilitado = signal(false);

  readonly pais = computed(() => phoneCountry(this.iso()));
  readonly mostrado = computed(() => displayPhoneNumber(this.iso(), this.numero()));
  readonly largoMaximo = computed(() => this.pais().max + (this.iso() === 'CR' ? 1 : 0));
  readonly ayuda = computed(() => {
    idioma();
    return this.iso() === 'CR' ? '8888 8888' : this.iso() === 'OTRO' ? t('Código de país y número') : digitos(this.pais());
  });

  private alCambiar: (valor: string | null) => void = () => {};
  alTocar: () => void = () => {};

  nombre(c: PhoneCountry): string { return nombrePais(c); }

  writeValue(valor: string | null | undefined): void {
    const { iso, number } = parsePhone(valor);
    this.iso.set(iso);
    this.numero.set(number);
  }
  registerOnChange(fn: (valor: string | null) => void): void { this.alCambiar = fn; }
  registerOnTouched(fn: () => void): void { this.alTocar = fn; }
  setDisabledState(deshabilitado: boolean): void { this.deshabilitado.set(deshabilitado); }

  elegirPais(iso: string): void {
    if (!iso || iso === this.iso()) return;
    this.iso.set(iso);
    // Si el número ya no cabe en el nuevo país, se recorta
    this.numero.set(cleanPhoneNumber(iso, this.numero()));
    this.emitir();
  }

  escribir(ev: CustomEvent): void {
    this.numero.set(cleanPhoneNumber(this.iso(), String((ev.detail as { value?: string | null }).value ?? '')));
    // El campo muestra siempre la versión limpia (sin letras ni dígitos de más)
    (ev.target as HTMLIonInputElement).value = this.mostrado();
    this.emitir();
  }

  private emitir(): void {
    this.alCambiar(buildPhone(this.iso(), this.numero()));
  }
}
