import { Invoice, InvoiceSummary } from './billing-api.service';

const money = new Intl.NumberFormat('es-CR', { style: 'currency', currency: 'CRC', minimumFractionDigits: 2, maximumFractionDigits: 2 });
const esc = (value: unknown) => String(value ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
export function invoiceMode(f: InvoiceSummary): string { return ('datosComprobante' in f ? (f as Invoice).datosComprobante?.modalidad : null) ?? f.modalidad ?? 'ELECTRONICA_SIMULADA'; }
export function invoiceId(f: InvoiceSummary): string { return ('datosComprobante' in f ? (f as Invoice).datosComprobante?.identificadorPublico : null) ?? f.identificadorPublico ?? `${invoiceMode(f) === 'NORMAL' ? 'INT' : 'SIM'}-${f.numeroFactura}`; }
export function invoiceLabel(f: InvoiceSummary): string {
  return f.tipoDocumento === 'NC' ? (invoiceMode(f) === 'NORMAL' ? 'Nota de crédito interna' : 'Nota de crédito simulada')
    : invoiceMode(f) === 'NORMAL' ? 'Factura normal' : 'Factura electrónica simulada';
}
function issued(f: Invoice): string {
  const utc = f.datosComprobante?.fechaEmisionUtc;
  if (!utc) return f.fechaEmision.replace('T', ' ') + ' (fecha registrada)';
  const date = new Date(/[Zz]|[+-]\d\d:\d\d$/.test(utc) ? utc : utc + 'Z');
  return Number.isNaN(date.getTime()) ? 'Fecha no disponible' : new Intl.DateTimeFormat('es-CR', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'America/Costa_Rica' }).format(date) + ' · Costa Rica';
}

// HTML imprimible; todos los datos de la operación se escapan antes de incorporarlos al documento.
export function invoiceDocument(f: Invoice): string {
  const extra = f.datosComprobante, emitter = extra?.emisor, fiscal = extra?.perfilFiscal;
  const simulation = invoiceMode(f) !== 'NORMAL';
  const rows = f.lineas.map(l => `<tr><td>${esc(l.descripcion)}<small>${esc(l.unidadMedida)} · CABYS ${esc(l.codigoCabys ?? 'No registrado')}</small></td>
    <td class="n">${esc(l.cantidad)}</td><td class="n">${money.format(l.precioUnitario)}</td><td class="n">${money.format(l.montoDescuento)}</td>
    <td class="n">${money.format(l.montoImpuesto)} (${esc(l.porcentajeImpuesto)} %)</td><td class="n">${money.format(l.totalLinea)}</td></tr>`).join('');
  return `<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><title>${esc(invoiceId(f))}</title>
    <style>body{font:14px 'Segoe UI',Arial,sans-serif;color:#172b22;margin:32px}h1,h2{color:#083d2b}h1{font-size:24px}h2{font-size:17px}header{border-bottom:2px solid #083d2b;padding-bottom:16px}.warning{padding:12px;border:2px solid #95352b;font-weight:bold}table{width:100%;border-collapse:collapse;margin:20px 0}td,th{padding:8px;border-bottom:1px solid #ddd;text-align:left;vertical-align:top}.n{text-align:right;white-space:nowrap}small{display:block;color:#52645b}dt{float:left;clear:left}dd{text-align:right;margin:8px 0}.totals{max-width:420px;margin-left:auto}p{overflow-wrap:anywhere}button{padding:10px} @media print{button{display:none}body{margin:12mm}tr{break-inside:avoid}thead{display:table-header-group}}</style></head><body>
    <button type="button" id="print-invoice">Imprimir / Guardar PDF</button>
    <header><h1>${esc(invoiceLabel(f))} · ${esc(invoiceId(f))}</h1><p>Reservación ${esc(f.codigoReserva)} · Estado ${esc(f.estado)}</p><p>${esc(issued(f))}</p></header>
    ${simulation ? '<p class="warning">DOCUMENTO DE SIMULACIÓN — SIN VALIDEZ TRIBUTARIA.</p><p>No enviado ni aceptado oficialmente por el Ministerio de Hacienda.</p>' : '<p>Comprobante interno de la operación registrada.</p>'}
    <h2>Emisor</h2><p>${emitter ? `${esc(emitter.nombreHotel)}<br>Identificación: ${esc(emitter.identificacion ?? 'No consta')}<br>${esc(emitter.direccion)}<br>${esc(emitter.telefono)} · ${esc(emitter.correo)}` : 'No constan datos históricos ampliados del emisor. No se sustituyeron con la configuración actual.'}</p>
    <h2>Receptor</h2><p>${esc(f.receptorNombre)}<br>${esc(f.receptorTipoId)} ${esc(f.receptorIdentificacion)}<br>${esc(f.receptorCorreo)}</p>
    ${fiscal ? `<p>${fiscal.nombreComercial ? esc(fiscal.nombreComercial) + '<br>' : ''}Actividad: ${esc(fiscal.codigoActividad)}<br>${esc(fiscal.provinciaNombre)} / ${esc(fiscal.cantonNombre)} / ${esc(fiscal.distritoNombre)}<br>${esc(fiscal.otrasSenas)}<br>+${esc(fiscal.codigoPaisTelefono)} ${esc(fiscal.telefono)}</p>` : ''}
    <table><thead><tr><th>Concepto</th><th class="n">Cantidad</th><th class="n">Precio unitario</th><th class="n">Descuento</th><th class="n">Impuesto</th><th class="n">Total</th></tr></thead><tbody>${rows}</tbody></table>
    <dl class="totals"><dt>Subtotal</dt><dd>${money.format(f.subtotal)}</dd><dt>Descuentos</dt><dd>${money.format(f.descuento)}</dd><dt>Impuestos</dt><dd>${money.format(f.impuesto)}</dd><dt><strong>Total</strong></dt><dd><strong>${money.format(f.total)}</strong></dd></dl>
    <h2>Pagos asociados al emitir</h2>${extra?.pagos.length ? `<table><thead><tr><th>Movimiento</th><th>Método</th><th class="n">Monto</th></tr></thead><tbody>${extra.pagos.map(p => `<tr><td>${esc(p.tipoMovimiento)}</td><td>${esc(p.metodo)}</td><td class="n">${money.format(p.monto)}</td></tr>`).join('')}</tbody></table>` : '<p>No constan movimientos en la instantánea de emisión.</p>'}
    ${simulation ? `<p>Procesamiento interno simulado: ${esc(f.estadoHacienda)}. Identificador técnico interno: ${esc(f.clave)}.</p>` : ''}
    ${f.referencia ? `<p>Documento relacionado: ${esc(f.referencia.numeroFactura)}. ${esc(f.razonReferencia)}</p>` : ''}
    ${f.notaCredito ? `<p>Anulado con nota de crédito ${esc(f.notaCredito.numeroFactura)}. ${esc(f.motivoAnulacion)}</p>` : ''}
    </body></html>`;
}
