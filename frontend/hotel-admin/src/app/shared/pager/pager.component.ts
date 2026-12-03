import {
  ChangeDetectionStrategy,
  Component,
  computed,
  input,
  output,
} from '@angular/core';

// Paginación "Anterior / Siguiente" para listados de la API (pagina + tamano)
@Component({
  selector: 'app-pager',
  standalone: true,
  template: `
    @if (total() > 0) {
      <nav aria-label="Paginación">
        <button type="button" [disabled]="page() <= 1 || busy()" (click)="pageChange.emit(page() - 1)">
          Anterior
        </button>
        <span>Página {{ page() }} de {{ pages() }} · {{ total() }} {{ noun() }}</span>
        <button type="button" [disabled]="page() >= pages() || busy()" (click)="pageChange.emit(page() + 1)">
          Siguiente
        </button>
      </nav>
    }
  `,
  styles: `
    nav {
      display: flex;
      flex-wrap: wrap;
      align-items: center;
      justify-content: center;
      gap: 18px;
      margin: 24px 0;
      font-size: 0.8rem;
      color: var(--muted);
    }
    button {
      border: 1px solid var(--border);
      border-radius: 24px;
      padding: 10px 18px;
      color: var(--green);
      background: white;
      font: inherit;
      cursor: pointer;
    }
    button:disabled {
      opacity: 0.55;
    }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PagerComponent {
  readonly page = input.required<number>();
  readonly total = input.required<number>();
  readonly size = input.required<number>();
  readonly noun = input('registros');
  readonly busy = input(false);
  readonly pageChange = output<number>();
  readonly pages = computed(() => Math.max(1, Math.ceil(this.total() / this.size())));
}
