import {
  ChangeDetectionStrategy,
  Component,
  computed,
  input,
  signal,
} from '@angular/core';

export interface ChartPoint {
  label: string;
  value: number;
}

// Gráfico de columnas de una sola serie: el título lo nombra (sin leyenda) y la tabla de la pantalla lo respalda
@Component({
  selector: 'app-column-chart',
  standalone: true,
  templateUrl: './column-chart.component.html',
  styleUrl: './column-chart.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ColumnChartComponent {
  readonly points = input.required<ChartPoint[]>();
  readonly label = input.required<string>();
  readonly format = input<(value: number) => string>((v) => v.toLocaleString('es-CR'));
  readonly max = input<number | null>(null);
  readonly active = signal<number | null>(null);

  // Escala redondeada a 1, 2 o 5 × 10ⁿ para que los ticks sean números limpios
  readonly scale = computed(() => {
    const top = this.max() ?? Math.max(0, ...this.points().map((p) => p.value));
    if (top <= 0) return { top: 1, ticks: [0] };
    const rough = top / 4;
    const power = 10 ** Math.floor(Math.log10(rough));
    const step = [1, 2, 5, 10].map((m) => m * power).find((s) => s >= rough) ?? rough;
    const ceiling = Math.ceil(top / step) * step;
    const ticks: number[] = [];
    for (let v = 0; v <= ceiling + step / 2; v += step) ticks.push(v);
    return { top: ceiling, ticks };
  });

  // Solo se rotula el extremo (máximo); el resto vive en el tooltip y en la tabla
  readonly peak = computed(() => {
    const values = this.points().map((p) => p.value);
    return values.length ? values.indexOf(Math.max(...values)) : -1;
  });

  // Con muchas columnas se muestran etiquetas del eje x espaciadas
  readonly labelEvery = computed(() => Math.max(1, Math.ceil(this.points().length / 12)));

  height(value: number): number {
    return Math.max(0, (value / this.scale().top) * 100);
  }

  tick(value: number): string {
    return Math.abs(value) >= 10000
      ? new Intl.NumberFormat('es-CR', { notation: 'compact', maximumFractionDigits: 1 }).format(value)
      : value.toLocaleString('es-CR');
  }
}
