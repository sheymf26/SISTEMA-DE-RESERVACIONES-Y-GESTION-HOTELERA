import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, input } from '@angular/core';
import { CrcPipe } from '../../shared/format';
import { utcDate } from '../notifications/notifications-api.service';

export interface OperationalState {
  idReserva: number; estadoReserva: string; situacion: string; estadoPago: string; saldoPorCobrar: number; saldoAFavor: number;
  entradaPrevistaUtc: string; salidaPrevistaUtc: string; checkInRealUtc: string | null; checkOutRealUtc: string | null; noShowRealUtc: string | null;
  historialLegado: boolean; puedeCheckIn: boolean; puedeNoShow: boolean; consultaUtc: string; porcentajeNoShow: number | null; retencionNoShow: number | null;
}
export const OPERATIONAL_LABELS: Record<string, string> = {
  RESERVA_FUTURA: 'Llegada futura', LLEGADA_PENDIENTE: 'Llegada pendiente', LLEGADA_ATRASADA: 'Llegada atrasada',
  PLAZO_ESTADIA_VENCIDO: 'Estadía prevista vencida sin ingreso', BLOQUEO_VENCIDO: 'Bloqueo pendiente de expirar',
  HOSPEDADO: 'Hospedado · check-in registrado', SALIDA_PENDIENTE: 'Salida pendiente', SALIDA_ATRASADA: 'Salida atrasada',
  CHECKOUT: 'Check-out registrado', CANCELADA: 'Cancelada', EXPIRADA: 'Expirada', NO_SHOW: 'Ausencia confirmada', NO_SHOW_LEGADO: 'Ausencia registrada previamente',
  PAGO_PENDIENTE: 'Pago pendiente', PAGO_COMPLETO: 'Pago completo', REEMBOLSO_PENDIENTE: 'Reembolso pendiente',
  SIN_COBRO_PENDIENTE: 'Sin cobro pendiente', REVISION_AUSENCIA: 'Revisar información financiera de ausencia', REVISION_FINANCIERA: 'Revisión financiera pendiente',
};
@Component({
  selector: 'app-operational-status', standalone: true, imports: [DatePipe, CrcPipe], changeDetection: ChangeDetectionStrategy.OnPush,
  template: `@if (state(); as o) {
    <section class="operation" [class.late]="o.situacion === 'LLEGADA_ATRASADA' || o.situacion === 'SALIDA_ATRASADA' || o.situacion === 'PLAZO_ESTADIA_VENCIDO'">
      <strong>{{ labels[o.situacion] ?? o.situacion }}</strong><span>{{ labels[o.estadoPago] ?? o.estadoPago }}</span>
      @if(o.saldoPorCobrar > 0) { <span>Por cobrar: {{ o.saldoPorCobrar | crc }}</span> }
      @if(o.saldoAFavor > 0) { <span>A favor: {{ o.saldoAFavor | crc }} · pendiente de registro financiero, sin transferencia automática.</span> }
      @if (detailed()) {
        <small>Ingreso previsto: {{ utc(o.entradaPrevistaUtc) | date:'dd/MM/yyyy HH:mm':'-0600' }} · Salida prevista: {{ utc(o.salidaPrevistaUtc) | date:'dd/MM/yyyy HH:mm':'-0600' }} (Costa Rica)</small>
        @if(o.checkInRealUtc) { <small>Check-in real: {{ utc(o.checkInRealUtc) | date:'dd/MM/yyyy HH:mm':'-0600' }}</small> }
        @if(o.checkOutRealUtc) { <small>Check-out real: {{ utc(o.checkOutRealUtc) | date:'dd/MM/yyyy HH:mm':'-0600' }}</small> }
        @if(o.noShowRealUtc) { <small>Ausencia confirmada: {{ utc(o.noShowRealUtc) | date:'dd/MM/yyyy HH:mm':'-0600' }}</small> }
        @if(o.historialLegado) { <small>Registro histórico: la fecha exacta del movimiento anterior no está disponible; no se ha reconstruido.</small> }
      }
    </section>
  }`,
  styles: [`.operation{display:flex;flex-direction:column;gap:5px;font-size:.8rem;border-left:3px solid var(--green);padding:8px 10px;margin:8px 0;background:var(--surface)}.late{border-left-color:#b42318;background:#fff3ef}small{color:var(--muted);line-height:1.5}`],
})
export class OperationalStatusComponent { readonly state = input<OperationalState | null | undefined>(); readonly detailed = input(false); readonly labels = OPERATIONAL_LABELS; readonly utc = utcDate; }
