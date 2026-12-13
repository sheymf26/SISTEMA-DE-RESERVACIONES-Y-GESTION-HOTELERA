import { beforeEach, describe, expect, it } from 'vitest';
import { idioma } from '../core/i18n/idioma';
import { errorTarjeta, formatearNumero, formatearVencimiento, leerVencimiento, luhn, marca } from './card';

describe('Tarjeta (validación local del pago simulado)', () => {
  // Estas pruebas revisan los textos en español
  beforeEach(() => idioma.set('es'));

  it('reconoce las marcas aceptadas', () => {
    expect(marca('4242 4242 4242 4242')).toBe('VISA');
    expect(marca('5555555555554444')).toBe('MASTERCARD');
    expect(marca('2223003122003222')).toBe('MASTERCARD');
    expect(marca('378282246310005')).toBe('AMEX');
    expect(marca('6011111111111117')).toBeNull();
  });

  it('valida el dígito verificador', () => {
    expect(luhn('4242 4242 4242 4242')).toBe(true);
    expect(luhn('4242424242424241')).toBe(false);
    expect(luhn('4242')).toBe(false);
  });

  it('formatea el número y el vencimiento mientras se escribe', () => {
    expect(formatearNumero('4242424242424242')).toBe('4242 4242 4242 4242');
    expect(formatearNumero('378282246310005')).toBe('3782 822463 10005');
    expect(formatearVencimiento('1230')).toBe('12/30');
    expect(leerVencimiento('12/30')).toEqual([12, 2030]);
    expect(leerVencimiento('13/30')).toBeNull();
  });

  it('explica el primer problema de la tarjeta', () => {
    const hoy = new Date(2026, 11, 12);
    expect(errorTarjeta('', '4242424242424242', '12/30', '123', hoy)).toContain('nombre');
    expect(errorTarjeta('Ana', '4242424242424241', '12/30', '123', hoy)).toContain('número');
    expect(errorTarjeta('Ana', '6011111111111117', '12/30', '123', hoy)).toContain('Visa');
    expect(errorTarjeta('Ana', '4242424242424242', '11/26', '123', hoy)).toContain('vencida');
    expect(errorTarjeta('Ana', '378282246310005', '12/30', '123', hoy)).toContain('4 dígitos');
    expect(errorTarjeta('Ana', '4242424242424242', '12/26', '123', hoy)).toBeNull();
  });
});
