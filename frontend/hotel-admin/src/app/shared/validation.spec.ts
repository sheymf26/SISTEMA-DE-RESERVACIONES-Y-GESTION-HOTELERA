import { describe, expect, it } from 'vitest';
import { cleanText, contactError, dateRangeError, decimalError, emailError, identificationError, integerError, nameError, normalizeContact, normalizeId, passwordError, phoneError, validDate } from './validation';
import { nonNegativeMoneyError, positiveMoneyError, MAX_MONEY } from './money';
import { CrcPipe, PhonePipe } from './format';

describe('Validación consistente de entradas', () => {
  it.each(['José María', '李', "O’Connor", 'Jean-Luc', 'A. Núñez', 'DʼÁvila'])('conserva nombres válidos: %s', name => expect(nameError(name)).toBeNull());
  it.each(['Cliente123', '---', '   ', '<script>', 'Persona@hotel'])('rechaza nombres inválidos: %s', name => expect(nameError(name)).not.toBeNull());
  it('normaliza espacios y Unicode sin perder tildes', () => expect(cleanText('  Jose\u0301   李  ')).toBe('José 李'));
  it('valida cédula por tipo, incluido prefijo 8, sin confundirla con DIMEX', () => { expect(identificationError('CEDULA', '8-1234-5678')).toBeNull(); expect(identificationError('CEDULA', '012345678')).toBeTruthy(); expect(identificationError('CEDULA', '12345678')).toBeTruthy(); });
  it('permite DIMEX de 11/12 dígitos y pasaportes internacionales compatibles', () => { expect(identificationError('DIMEX', '12345678901')).toBeNull(); expect(identificationError('DIMEX', '123456789012')).toBeNull(); expect(identificationError('DIMEX', '02345678901')).toBeTruthy(); expect(identificationError('PASAPORTE', 'ab 12345')).toBeNull(); expect(normalizeId(' ab-12345 ')).toBe('AB12345'); });
  it('la identificación opcional del huésped no permite un formato incorrecto si se proporciona', () => { expect(identificationError(null, '', true)).toBeNull(); expect(identificationError('CEDULA', '123', true)).toBeTruthy(); expect(identificationError(null, '123456789', true)).toBeTruthy(); });
  it.each(['a@@b.cr', 'a@b', 'a..b@hotel.cr', 'a b@hotel.cr', '.a@hotel.cr'])('rechaza correo incorrecto: %s', value => expect(emailError(value)).toBeTruthy());
  it('normaliza contacto sin alterar otros identificadores ni enviar separadores', () => {
    const d = normalizeContact({ nombre: '  María  José ', apellidos: ' O’Connor ', correo: ' Persona@Example.Invalid ', telefono: '+506 (2222)-3333', id: 12 });
    expect(d).toEqual({ nombre: 'María José', apellidos: 'O’Connor', correo: 'persona@example.invalid', telefono: '+50622223333', id: 12 }); expect(contactError(d)).toBeNull();
  });
  it('acepta país y rechaza teléfonos cortos, letras y extensiones arbitrarias', () => { expect(phoneError('+44 20 1234 5678')).toBeNull(); expect(phoneError('2222-3333')).toBeNull(); expect(phoneError('123')).toBeTruthy(); expect(phoneError('22223333 ext123')).toBeTruthy(); });
  it.each([NaN, Infinity, -1, 1.5, 51])('rechaza cantidad inválida sin redondearla: %s', n => expect(integerError(n, 'Cantidad', 1, 50)).toBeTruthy());
  it('distingue cero, monto negativo, exceso y precisión monetaria', () => { expect(nonNegativeMoneyError(0)).toBeNull(); expect(positiveMoneyError(0)).toContain('mayor'); expect(positiveMoneyError(-1)).toContain('mayor'); expect(positiveMoneyError(MAX_MONEY + 1)).toContain('límite'); expect(positiveMoneyError(10.001)).toContain('dos decimales'); expect(positiveMoneyError(Infinity)).toContain('numérico'); expect(positiveMoneyError(MAX_MONEY)).toBeNull(); });
  it('rechaza fechas imposibles y conserva intervalos inclusivos de un día', () => { expect(validDate('2026-02-29')).toBe(false); expect(validDate('0000-01-01')).toBe(false); expect(validDate('2028-02-29')).toBe(true); expect(dateRangeError('2026-12-11', '2026-12-11')).toBeTruthy(); expect(dateRangeError('2026-12-11', '2026-12-11', true)).toBeNull(); expect(dateRangeError('2026-12-12', '2026-12-11')).toBeTruthy(); });
  it('permite cuatro decimales solo para parámetros y limita porcentajes', () => { expect(decimalError(12.1234, 'Parámetro', 0, 100, 4)).toBeNull(); expect(decimalError(12.12345, 'Parámetro', 0, 100, 4)).toBeTruthy(); expect(decimalError(101, 'Porcentaje', 0, 100)).toBeTruthy(); });
  it('presenta dinero y teléfono sin cambiar sus valores', () => {
    expect(new CrcPipe().transform(390000).replace(/[\s\u00a0]/g, '')).toBe('₡390000,00'); expect(new CrcPipe().transform(NaN)).toBe('—');
    expect(new PhonePipe().transform('22223333')).toBe('2222 3333'); expect(new PhonePipe().transform('+50622223333')).toBe('+506 2222 3333');
  });
  it('mantiene la política de contraseña de la API sin cambiar las credenciales existentes', () => { expect(passwordError('Contraseña123')).toBeNull(); expect(passwordError('Nombre １２３')).toBeNull(); expect(passwordError('a1')).toBeTruthy(); expect(passwordError('a1'.repeat(65))).toBeTruthy(); });
});
