import { describe, expect, it } from 'vitest';
import { qrSvg } from './qr';

describe('qrSvg', () => {
  it('genera un QR cuadrado con margen para un token de 43 caracteres', () => {
    const { lado, trazo } = qrSvg('q2B6m0kq0nO0t1jZ8u2fM3l5Yx7wV9rC4aD1eF6gH8i');
    // Versión 3 (29 módulos) o mayor, más 4 de margen a cada lado
    expect(lado).toBeGreaterThanOrEqual(29 + 8);
    expect(trazo.startsWith('M4 4h1v1h-1z')).toBe(true); // esquina del patrón de posición
    expect(trazo).toMatch(/^(M\d+ \d+h1v1h-1z)+$/);
  });

  it('el mismo texto produce el mismo dibujo', () => {
    expect(qrSvg('APP-ABC').trazo).toBe(qrSvg('APP-ABC').trazo);
  });
});
