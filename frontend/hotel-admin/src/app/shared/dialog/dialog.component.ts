import {
  ChangeDetectionStrategy,
  Component,
  ElementRef,
  OnDestroy,
  OnInit,
  inject,
  input,
  output,
} from '@angular/core';
import { IconComponent } from '../icon/icon.component';

// Ventana modal ligera: el padre la muestra con @if y la cierra al recibir (closed)
@Component({
  selector: 'app-dialog',
  standalone: true,
  imports: [IconComponent],
  template: `
    <div class="backdrop" (click)="dismiss()"></div>
    <section
      class="panel"
      role="dialog"
      aria-modal="true"
      [attr.aria-label]="title()"
      [style.--dialog-width]="width()"
      tabindex="-1"
    >
      <header>
        <h2>{{ title() }}</h2>
        <button
          type="button"
          (click)="dismiss()"
          [disabled]="busy()"
          aria-label="Cerrar ventana"
        >
          <app-icon name="close" />
        </button>
      </header>
      <div class="body"><ng-content /></div>
    </section>
  `,
  styleUrl: './dialog.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
  host: { '(document:keydown.escape)': 'dismiss()' },
})
export class DialogComponent implements OnInit, OnDestroy {
  private readonly host = inject(ElementRef<HTMLElement>);
  readonly title = input.required<string>();
  readonly busy = input(false);
  readonly width = input('760px');
  readonly closed = output<void>();
  private previous: Element | null = null;

  ngOnInit(): void {
    this.previous = document.activeElement;
    document.body.style.overflow = 'hidden';
    queueMicrotask(() =>
      (this.host.nativeElement.querySelector('.panel') as HTMLElement)?.focus(),
    );
  }

  ngOnDestroy(): void {
    document.body.style.overflow = '';
    (this.previous as HTMLElement | null)?.focus?.();
  }

  dismiss(): void {
    if (!this.busy()) this.closed.emit();
  }
}
