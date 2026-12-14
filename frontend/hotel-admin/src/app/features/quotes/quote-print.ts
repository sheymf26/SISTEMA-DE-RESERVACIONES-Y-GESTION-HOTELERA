import { HotelInfo } from '../settings/settings-api.service';
import { QuoteDetail } from './quotes-api.service';

const money = new Intl.NumberFormat('es-CR', { style: 'currency', currency: 'CRC', maximumFractionDigits: 2 });

function esc(value: unknown): string {
  return String(value ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]!);
}

function date(value: string | null): string {
  if (!value) return '—';
  const [y, m, d] = value.slice(0, 10).split('-');
  return `${d}/${m}/${y}`;
}

// Documento imprimible de la cotización (el navegador lo guarda como PDF desde "Imprimir")
export function quoteDocument(detail: QuoteDetail, hotel: HotelInfo | null, logo: string | null): string {
  const q = detail.cotizacion;
  const rooms = detail.habitaciones
    .map(
      (h) => `<tr><td>${esc(h.tipoHabitacion)}<small>${h.adultos} adulto(s)${h.ninos ? `, ${h.ninos} niño(s)` : ''} por habitación</small></td>
        <td class="n">${h.cantidad}</td><td class="n">${h.noches}</td><td class="n">${money.format(h.precioNochePromedio)}</td>
        <td class="n">${money.format(h.subtotal)}</td></tr>`,
    )
    .join('');
  const services = detail.servicios
    .map(
      (s) => `<tr><td>${esc(s.producto)}</td><td class="n">${s.cantidad}</td><td></td>
        <td class="n">${money.format(s.precioUnitario)}</td><td class="n">${money.format(s.subtotal)}</td></tr>`,
    )
    .join('');
  const row = (label: string, value: number, strong = false) =>
    value || strong ? `<tr${strong ? ' class="total"' : ''}><td>${label}</td><td class="n">${money.format(value)}</td></tr>` : '';
  return `<!DOCTYPE html><html lang="es"><head><meta charset="utf-8"><title>Cotización ${esc(q.codigoCotizacion)}</title>
<style>
  body{font-family:"Segoe UI",Arial,sans-serif;color:#172b22;margin:40px;font-size:13px}
  header{display:flex;justify-content:space-between;gap:24px;border-bottom:2px solid #083d2b;padding-bottom:16px}
  header img{max-height:80px;max-width:200px;object-fit:contain}
  h1{color:#083d2b;margin:0 0 4px;font-size:22px} h2{color:#083d2b;font-size:15px;margin:24px 0 8px}
  .muted,small{color:#68766c} small{display:block}
  table{width:100%;border-collapse:collapse} th,td{text-align:left;padding:8px;border-bottom:1px solid #e2e6e2;vertical-align:top}
  th{color:#68766c;font-weight:500;font-size:12px} .n{text-align:right;white-space:nowrap}
  .totals{width:340px;margin-left:auto;margin-top:12px} .total td{font-weight:700;color:#083d2b;font-size:15px}
  .facts{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:16px}
  .note{margin-top:28px;padding:12px;border:1px solid #e2e6e2;border-radius:8px;color:#68766c}
  @media print{body{margin:16mm}}
</style></head><body>
<header>
  <div>
    ${logo ? `<img src="${logo}" alt="">` : ''}
    <h1>${esc(hotel?.nombreHotel ?? 'Hotel Paraíso')}</h1>
    <div class="muted">${[hotel?.direccion, hotel?.telefono, hotel?.correo].filter(Boolean).map(esc).join(' · ')}</div>
  </div>
  <div style="text-align:right">
    <h1>Cotización</h1>
    <div><strong>${esc(q.codigoCotizacion)}</strong></div>
    <div class="muted">Emitida ${date(q.fechaCreacion)} · válida hasta ${date(q.fechaVencimiento)}</div>
  </div>
</header>
<div class="facts">
  <div><small>Cliente</small><strong>${esc(q.nombreCliente)}</strong><small>${[q.telefono, q.correo].filter(Boolean).map(esc).join(' · ')}</small></div>
  <div><small>Entrada</small><strong>${date(q.fechaEntrada)}</strong></div>
  <div><small>Salida</small><strong>${date(q.fechaSalida)}</strong><small>${q.noches} noche(s)</small></div>
</div>
<h2>Detalle</h2>
<table>
  <thead><tr><th>Concepto</th><th class="n">Cant.</th><th class="n">Noches</th><th class="n">Precio</th><th class="n">Subtotal</th></tr></thead>
  <tbody>${rooms}${services}</tbody>
</table>
<table class="totals"><tbody>
  ${row('Hospedaje', q.subtotal)}
  ${q.montoDescuento ? `<tr><td>Descuento${q.descuento ? ` (${esc(q.descuento)})` : ''}</td><td class="n">−${money.format(q.montoDescuento)}</td></tr>` : ''}
  ${row('Servicios adicionales', q.subtotalServicios)}
  ${row('Cargo por servicio', q.cargoServicio)}
  ${row('Impuestos', q.montoImpuesto)}
  ${row('Total', q.total, true)}
  <tr><td>Anticipo para reservar (${q.porcentajeAnticipo} %)</td><td class="n">${money.format(q.anticipo)}</td></tr>
</tbody></table>
${q.observaciones ? `<h2>Observaciones</h2><p>${esc(q.observaciones)}</p>` : ''}
<p class="note">Esta cotización es una propuesta de precio: no reserva habitaciones ni garantiza disponibilidad.
Al confirmarla se verifican la disponibilidad y las tarifas vigentes, y se solicita el anticipo indicado.</p>
<script>window.onload=function(){window.print()}</script>
</body></html>`;
}

export function blobToDataUrl(blob: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result));
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(blob);
  });
}
