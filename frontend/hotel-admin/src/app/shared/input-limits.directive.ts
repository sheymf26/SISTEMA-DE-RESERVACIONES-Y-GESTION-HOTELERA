import { Directive, ElementRef, computed, inject, input } from '@angular/core';

// Limitan lo que se puede escribir (la validación al guardar sigue en validation.ts y en la API)

export function idMaxLength(type: string | null | undefined): number {
  return type === 'CEDULA' ? 9 : type === 'DIMEX' ? 12 : 20;
}

export function sanitizeId(type: string | null | undefined, value: string): string {
  const clean = type === 'PASAPORTE' ? value.toUpperCase().replace(/[^A-Z0-9]/g, '') : value.replace(/\D/g, '');
  return clean.slice(0, idMaxLength(type));
}

// Reescribe el valor y avisa a ngModel con un nuevo evento input (la segunda vuelta ya no cambia nada)
function rewrite(el: HTMLInputElement, clean: string): void {
  if (el.value === clean) return;
  el.value = clean;
  el.dispatchEvent(new Event('input', { bubbles: true }));
}

@Directive({
  selector: 'input[appIdInput]',
  standalone: true,
  host: { '(input)': 'onInput()', '[attr.maxlength]': 'max()', '[attr.inputmode]': 'mode()' },
})
export class IdInputDirective {
  readonly appIdInput = input<string | null | undefined>(null);
  private readonly el = inject<ElementRef<HTMLInputElement>>(ElementRef).nativeElement;
  readonly max = computed(() => idMaxLength(this.appIdInput()));
  readonly mode = computed(() => (this.appIdInput() === 'PASAPORTE' ? 'text' : 'numeric'));

  onInput(): void {
    rewrite(this.el, sanitizeId(this.appIdInput(), this.el.value));
  }
}
