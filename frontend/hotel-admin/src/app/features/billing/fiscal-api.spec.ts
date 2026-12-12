import { describe, expect, it } from 'vitest';
import { FiscalData, fiscalError, normalizeFiscal } from './fiscal-api.service';
export const fiscalFixture: FiscalData = {
  nombreRazonSocial: 'Óscar 李', nombreComercial: null, tipoIdentificacion: 'CEDULA', identificacion: '812345678',
  codigoActividad: '551001', provincia: '1', canton: '101', distrito: '10101', otrasSenas: null,
  codigoPaisTelefono: '506', telefono: '22223333', correo: 'prueba@example.invalid', versionEsperada: null,
};
describe('Formato de datos fiscales', () => {
  it('admite cédula física que empieza con 8 y nombres Unicode', () => expect(fiscalError(fiscalFixture)).toBeNull());
  it('normaliza presentación sin perder datos', () => {
    const result = normalizeFiscal({ ...fiscalFixture, nombreRazonSocial: '  Óscar  李 ', identificacion: '8-1234-5678', codigoPaisTelefono: '+506', telefono: '(2222) 3333', correo: ' PRUEBA@example.invalid ' });
    expect(result.nombreRazonSocial).toBe('Óscar 李'); expect(result.identificacion).toBe('812345678');
    expect(result.telefono).toBe('22223333'); expect(result.correo).toBe('prueba@example.invalid');
  });
  it('distingue nombres personales de razones sociales con números', () => {
    expect(fiscalError({ ...fiscalFixture, nombreRazonSocial: 'Empresa 24' })).toContain('no admite números');
    expect(fiscalError({ ...fiscalFixture, tipoIdentificacion: 'JURIDICA', identificacion: '3-101-A00001', nombreRazonSocial: 'Empresa 24' })).toBeNull();
  });
  it('rechaza identificaciones incompletas y campos fiscales inválidos', () => {
    for (const values of [{ identificacion: '123' }, { identificacion: '012345678' }, { telefono: '123' },
      { correo: 'sin correo' }, { codigoActividad: '000000' }, { distrito: '20101' }])
      expect(fiscalError({ ...fiscalFixture, ...values })).not.toBeNull();
  });
});
