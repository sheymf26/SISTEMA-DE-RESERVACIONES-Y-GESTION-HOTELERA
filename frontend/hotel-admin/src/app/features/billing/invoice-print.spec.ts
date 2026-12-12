import { describe, expect, it } from 'vitest';
import { Invoice } from './billing-api.service';
import { invoiceDocument } from './invoice-print';

function fixture(simulated = true): Invoice {
  return { numeroFactura: 'FAC-00000001', idFactura: 1, tipoDocumento: 'FE', codigoReserva: 'RES-1', receptorNombre: '<img src=x onerror=alert(1)>',
    receptorTipoId: 'JURIDICA', receptorIdentificacion: '3101123456', receptorCorreo: 'prueba@example.invalid', fechaEmision: '2026-12-11T12:00:00',
    estado: 'PAGADA', estadoHacienda: 'ACEPTADA', clave: '123', subtotal: 1000, descuento: 0, impuesto: 130, total: 1130,
    datosComprobante: { modalidad: simulated ? 'ELECTRONICA_SIMULADA' : 'NORMAL', identificadorPublico: simulated ? 'SIM-FAC-1' : 'INT-FAC-1',
      emisor: { nombreHotel: 'Hotel histórico', identificacion: '3101123456', telefono: null, correo: null, direccion: null },
      perfilFiscal: null, pagos: [], fechaEmisionUtc: '2026-12-11T18:00:00' }, lineas: [] } as unknown as Invoice;
}
describe('Comprobante imprimible', () => {
  it('identifica claramente la simulación y usa la instantánea histórica', () => {
    const html = invoiceDocument(fixture()); expect(html).toContain('DOCUMENTO DE SIMULACIÓN — SIN VALIDEZ TRIBUTARIA.');
    expect(html).toContain('SIM-FAC-1'); expect(html).toContain('Hotel histórico'); expect(html).toContain('Costa Rica');
  });
  it('distingue la factura normal y no la presenta como electrónica aceptada', () => {
    const html = invoiceDocument(fixture(false)); expect(html).toContain('Factura normal'); expect(html).toContain('INT-FAC-1');
    expect(html).not.toContain('Procesamiento interno simulado'); expect(html).not.toContain('DOCUMENTO DE SIMULACIÓN');
  });
  it('escapa los datos del receptor al construir la vista de impresión', () => {
    const html = invoiceDocument(fixture()); expect(html).toContain('&lt;img'); expect(html).not.toContain('<img src=x');
    expect(html).not.toContain('onclick=');
  });
});
