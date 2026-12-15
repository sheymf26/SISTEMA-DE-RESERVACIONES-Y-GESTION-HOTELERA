import { ChangeDetectionStrategy, Component, computed, forwardRef, input, signal } from '@angular/core';
import { ControlValueAccessor, NG_VALUE_ACCESSOR } from '@angular/forms';
import {
  PHONE_COUNTRIES, buildPhone, cleanPhoneNumber, digitsLabel, parsePhone, phoneCountry,
} from './phone-countries';

// Teléfono con selector de código de país (Costa Rica +506 por defecto). Se usa con [(ngModel)]
@Component({
  selector: 'app-phone-field',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  providers: [{ provide: NG_VALUE_ACCESSOR, useExisting: forwardRef(() => PhoneFieldComponent), multi: true }],
  template: `
    <span class="phone-field">
      <!-- Cerrado muestra solo el código (+506); al abrirlo, la lista completa con los nombres -->
      <span class="country" [class.disabled]="disabled()">
        <span class="code" aria-hidden="true">{{ country().dial ? '+' + country().dial : '+…' }}</span>
        <select aria-label="Código de país" [title]="country().name" [disabled]="disabled()"
          (change)="pickCountry($any($event.target).value)" (blur)="onTouched()">
          @for (c of countries; track c.iso) {
            <option [value]="c.iso" [selected]="c.iso === iso()">{{ c.dial ? '+' + c.dial : '+…' }} {{ c.name }}</option>
          }
        </select>
      </span>
      <input type="tel" inputmode="tel" autocomplete="tel-national" [attr.aria-label]="label()"
        [value]="shown()" [attr.maxlength]="maxLength()" [placeholder]="placeholder()" [disabled]="disabled()"
        (input)="typeNumber($any($event.target))" (blur)="onTouched()" />
    </span>
  `,
  // Mismo aspecto que los campos de shared/styles/_forms.scss (esos estilos no entran a este componente)
  styles: [`
    :host { display: block; min-width: 0; }
    .phone-field { display: flex; gap: 6px; width: 100%; }
    .country, input {
      min-height: 42px; border: 1px solid #cbd3cc; border-radius: 9px; background: white;
      color: var(--text); font: inherit; font-size: 0.82rem; font-weight: 400;
    }
    .country { position: relative; flex: 0 0 auto; display: flex; align-items: center; gap: 4px; padding: 0 8px 0 10px; }
    .country::after { content: ''; border: 4px solid transparent; border-top-color: currentColor; margin-top: 4px; }
    .country:focus-within { outline: 2px solid var(--green-secondary); outline-offset: 2px; }
    /* El select invisible cubre la caja: recibe el clic y el teclado */
    .country select { position: absolute; inset: 0; width: 100%; height: 100%; opacity: 0; cursor: pointer; font: inherit; }
    .country.disabled { background: #f4f6f4; color: var(--muted); }
    input { flex: 1 1 auto; width: 100%; min-width: 0; padding: 8px 10px; }
    input:disabled { background: #f4f6f4; color: var(--muted); }
  `],
})
export class PhoneFieldComponent implements ControlValueAccessor {
  readonly label = input('Teléfono');
  readonly countries = PHONE_COUNTRIES;
  readonly iso = signal('CR');
  readonly number = signal('');
  readonly disabled = signal(false);

  readonly country = computed(() => phoneCountry(this.iso()));
  readonly shown = computed(() => this.number());
  readonly maxLength = computed(() => this.country().max);
  readonly placeholder = computed(() =>
    this.iso() === 'CR' ? '88888888' : this.iso() === 'OTRO' ? 'Código de país y número' : digitsLabel(this.country()),
  );

  private onChange: (value: string | null) => void = () => {};
  onTouched: () => void = () => {};

  writeValue(value: string | null | undefined): void {
    const { iso, number } = parsePhone(value);
    this.iso.set(iso);
    this.number.set(number);
  }
  registerOnChange(fn: (value: string | null) => void): void { this.onChange = fn; }
  registerOnTouched(fn: () => void): void { this.onTouched = fn; }
  setDisabledState(disabled: boolean): void { this.disabled.set(disabled); }

  pickCountry(iso: string): void {
    this.iso.set(iso);
    // Si el número ya no cabe en el nuevo país, se recorta
    this.number.set(cleanPhoneNumber(iso, this.number()));
    this.emit();
  }

  typeNumber(el: HTMLInputElement): void {
    this.number.set(cleanPhoneNumber(this.iso(), el.value));
    // El campo muestra siempre la versión limpia (sin letras ni dígitos de más)
    el.value = this.shown();
    this.emit();
  }

  private emit(): void {
    this.onChange(buildPhone(this.iso(), this.number()));
  }
}
