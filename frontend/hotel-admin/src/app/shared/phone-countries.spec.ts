import { describe, expect, it } from 'vitest';
import { buildPhone, cleanPhoneNumber, parsePhone, phoneLengthProblem } from './phone-countries';

describe('Teléfonos con código de país', () => {
  it('Costa Rica es el predeterminado y se guarda con 8 dígitos', () => {
    expect(parsePhone(null)).toEqual({ iso: 'CR', number: '' });
    expect(parsePhone('8888-9999')).toEqual({ iso: 'CR', number: '88889999' });
    expect(parsePhone('+50688889999')).toEqual({ iso: 'CR', number: '88889999' });
    expect(buildPhone('CR', '8888 9999')).toBe('88889999');
    expect(cleanPhoneNumber('CR', '888899990000')).toBe('88889999');
  });

  it('otros países se guardan con + y su código', () => {
    expect(buildPhone('US', '5551234567')).toBe('+15551234567');
    expect(parsePhone('+15551234567')).toEqual({ iso: 'US', number: '5551234567' });
    expect(parsePhone('+593991234567')).toEqual({ iso: 'EC', number: '991234567' });
    expect(parsePhone('+35312345678')).toEqual({ iso: 'OTRO', number: '35312345678' });
    expect(buildPhone('OTRO', '35312345678')).toBe('+35312345678');
    expect(buildPhone('MX', '')).toBeNull();
  });

  it('revisa la cantidad de dígitos del país', () => {
    expect(phoneLengthProblem('8888')?.iso).toBe('CR');
    expect(phoneLengthProblem('88889999')).toBeNull();
    expect(phoneLengthProblem('+1555123')?.iso).toBe('US');
    expect(phoneLengthProblem(null)).toBeNull();
  });
});
