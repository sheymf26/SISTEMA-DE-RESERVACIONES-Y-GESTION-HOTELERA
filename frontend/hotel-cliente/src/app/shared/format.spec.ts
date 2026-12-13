import { beforeEach, describe, expect, it } from 'vitest';
import { idioma } from '../core/i18n/idioma';
import { addDays, day, money, nights } from './format';

describe('Formatos de Costa Rica', () => {
  // Estas pruebas revisan los textos en español
  beforeEach(() => idioma.set('es'));

  it('muestra colones con dos decimales', () => {
    expect(money(37290)).toContain('₡');
    expect(money(37290)).toMatch(/37.290,00$/);
    expect(money(null)).toMatch(/0,00$/);
  });

  it('no corre de día las fechas sin hora por la zona del teléfono', () => {
    expect(day('2026-12-12')).toContain('12');
    expect(day('2026-12-12')).toContain('2026');
  });

  it('calcula noches y fechas', () => {
    expect(nights('2026-12-12', '2026-12-14')).toBe(2);
    expect(nights('2026-12-14', '2026-12-12')).toBe(0);
    expect(addDays('2026-12-31', 1)).toBe('2027-01-01');
  });
});
