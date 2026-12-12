import { describe, expect, it } from 'vitest';
import { positiveMoneyError } from './money';

describe('Monto enviado a la API', () => {
  it('distingue cero, monto excesivo, decimales inválidos y valores no finitos', () => {
    expect(positiveMoneyError(0)).toContain('mayor que cero');
    expect(positiveMoneyError(10_000_000_000)).toContain('límite numérico');
    expect(positiveMoneyError(12.345)).toContain('dos decimales');
    expect(positiveMoneyError(Number.POSITIVE_INFINITY)).toContain('numérico válido');
    expect(positiveMoneyError(56_250)).toBeNull();
  });
});
