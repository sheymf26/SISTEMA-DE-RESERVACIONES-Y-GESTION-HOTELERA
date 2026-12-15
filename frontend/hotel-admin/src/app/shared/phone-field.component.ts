import { ChangeDetectionStrategy, Component, computed, forwardRef, input, signal } from '@angular/core';
import { ControlValueAccessor, NG_VALUE_ACCESSOR } from '@angular/forms';
import {
  PHONE_COUNTRIES, buildPhone, cleanPhoneNumber, digitsLabel, displayPhoneNumber, parsePhone, phoneCountry,
} from './phone-countries';

// Teléfono con selector de código de país (Costa Rica +506 por defecto). Se usa con [(ngModel)]
@Component({
  selector: 'app-phone-field',
  standalone: true,
  changeDetection: ChangeDetectionStrategy.OnPush,
  providers: [{ provide: NG_VALUE_ACCESSOR, useExisting: forwardRef(() => PhoneFieldComponent), multi: true }],
  template: `
    <span class="phone-field">
      <select aria-label="Código de país" [disabled]="disabled()" (change)="pickCountry($any($event.target).value)" (blur)="onTouched()">
        @for (c of countries; track c.iso) {
          <option [value]="c.iso" [selected]="c.iso === iso()">{{ c.dial ? '+' + c.dial : '+…' }} {{ c.name }}</option>
        }
      </select>
      <input type="tel" inputmode="tel" autocomplete="tel-national" [attr.aria-label]="label()"
        [value]="shown()" [attr.maxlength]="maxLength()" [placeholder]="placeholder()" [disabled]="disabled()"
        (input)="typeNumber($any($event.target))" (blur)="onTouched()" />
    </span>
  `,
  styles: [`
    :host { display: block; }
    .phone-field { display: flex; gap: 6px; width: 100%; }
    select { flex: 0 0 auto; max-width: 46%; }
    input { flex: 1 1 auto; min-width: 0; }
  `],
})
export class PhoneFieldComponent implements ControlValueAccessor {
  readonly label = input('Teléfono');
  readonly countries = PHONE_COUNTRIES;
  readonly iso = signal('CR');
  readonly number = signal('');
  readonly disabled = signal(false);

  readonly country = computed(() => phoneCountry(this.iso()));
  readonly shown = computed(() => displayPhoneNumber(this.iso(), this.number()));
  // Costa Rica lleva un espacio en medio (8888 8888)
  readonly maxLength = computed(() => this.country().max + (this.iso() === 'CR' ? 1 : 0));
  readonly placeholder = computed(() =>
    this.iso() === 'CR' ? '8888 8888' : this.iso() === 'OTRO' ? 'Código de país y número' : digitsLabel(this.country()),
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
