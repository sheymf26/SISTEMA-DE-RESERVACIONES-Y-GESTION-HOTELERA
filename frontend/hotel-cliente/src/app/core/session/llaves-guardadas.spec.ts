import { beforeEach, describe, expect, it } from 'vitest';
import { conservarSolo, guardarLlave, olvidarLlaves, tokenLlave } from './llaves-guardadas';

describe('llaves guardadas', () => {
  beforeEach(() => localStorage.clear());

  it('guarda y lee el token por tarjeta', () => {
    guardarLlave(7, 'token-7', '2026-12-20T12:00:00');
    expect(tokenLlave(7)).toBe('token-7');
    expect(tokenLlave(8)).toBeNull();
  });

  it('descarta las que ya no están vigentes y no toca otras claves', () => {
    localStorage.setItem('hc_refresh', 'r');
    guardarLlave(1, 'a', 'x');
    guardarLlave(2, 'b', 'x');
    conservarSolo([2]);
    expect(tokenLlave(1)).toBeNull();
    expect(tokenLlave(2)).toBe('b');
    expect(localStorage.getItem('hc_refresh')).toBe('r');
  });

  it('al cerrar sesión se borran todas', () => {
    guardarLlave(3, 'c', 'x');
    olvidarLlaves();
    expect(tokenLlave(3)).toBeNull();
  });
});
