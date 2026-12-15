import { describe, expect, it } from 'vitest';
import { formatIban, isValidCostaRicaIban, normalizeIban } from './iban';

describe('IBAN de Costa Rica', () => {
  it('acepta el ejemplo oficial con espacios y lo conserva normalizado', () => {
    const value = 'cr05 0152 0200 1026 2840 66';
    expect(isValidCostaRicaIban(value)).toBe(true);
    expect(normalizeIban(value)).toBe('CR05015202001026284066');
    expect(formatIban(value)).toBe('CR05 0152 0200 1026 2840 66');
  });

  it('acepta cualquier CR + 20 dígitos (no revisa dígitos de control)', () => {
    expect(isValidCostaRicaIban('CR06015202001026284066')).toBe(true);
  });

  it('rechaza estructuras incorrectas', () => {
    for (const value of ['CR0501520200102628406',
      'CR0501520200102628406A', 'US05015202001026284066'])
      expect(isValidCostaRicaIban(value)).toBe(false);
  });
});
