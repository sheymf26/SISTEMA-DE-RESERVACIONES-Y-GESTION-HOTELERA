import { DatePipe } from '@angular/common';
import { describe, expect, it } from 'vitest';
import { utcInstant } from './format';

describe('Evidencia de aceptación en UTC', () => {
  it('conserva el instante de SQL sin sumar la diferencia de Costa Rica', () => {
    const input = utcInstant('2026-12-11T22:43:00');
    expect(input).toBe('2026-12-11T22:43:00Z');
    expect(new DatePipe('en-US').transform(input, 'yyyy-MM-dd HH:mm', 'UTC'))
      .toBe('2026-12-11 22:43');
  });

  it('respeta zonas explícitas y el cruce de medianoche', () => {
    expect(utcInstant('2026-12-12T00:43:00Z')).toBe('2026-12-12T00:43:00Z');
    const input = utcInstant('2026-12-11T18:43:00-06:00');
    expect(input).toBe('2026-12-11T18:43:00-06:00');
    expect(new DatePipe('en-US').transform(input, 'yyyy-MM-dd HH:mm', 'UTC'))
      .toBe('2026-12-12 00:43');
  });
});
