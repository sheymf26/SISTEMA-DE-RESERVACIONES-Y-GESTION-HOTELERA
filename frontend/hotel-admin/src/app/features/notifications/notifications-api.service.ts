import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, computed, effect, inject, signal } from '@angular/core';
import { DeliveryState, NotificationsStreamService } from './notifications-stream.service';
import { Subscription, catchError, exhaustMap, of, timer } from 'rxjs';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';

export type Priority = 'IMPORTANTE' | 'MEDIA' | 'NO_IMPORTANTE';
export type NotificationView = 'TODAS' | 'SIN_LEER' | 'HOY' | 'AYER' | 'IMPORTANTES' | 'LEIDAS' | 'FUTURAS';
export interface HotelNotification {
  idNotificacion: number; tipo: string; prioridad: Priority; titulo: string; descripcion: string;
  departamento: string; ruta: string; fechaCreacionUtc: string; fechaProgramadaUtc: string | null;
  fechaCancelacionUtc: string | null; fechaLecturaUtc: string | null; fechaCalendario: string;
  disponible: boolean; totalRegistros: number;
}
export interface NotificationSummary {
  sinLeer: number; hoy: number; ayer: number; importantes: number; leidas: number;
  ultimoId: number; huella: number; modulos: { modulo: string; cantidad: number }[];
}
export interface NotificationDay { fecha: string; cantidad: number; importantes: number; programadas: number }
export interface Reminder { clave: string; titulo: string; descripcion: string; prioridad: Priority; fechaProgramadaUtc: string }
export function utcDate(value: string): string { return /(?:Z|[+-]\d\d:\d\d)$/i.test(value) ? value : `${value}Z`; }
export function costaRicaDay(date = new Date()): string {
  const p = new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Costa_Rica', year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(date);
  return ['year', 'month', 'day'].map(k => p.find(v => v.type === k)!.value).join('-');
}
export function monthDays(month: string): (string | null)[] {
  const [year, m] = month.split('-').map(Number);
  const start = new Date(Date.UTC(year, m - 1, 1));
  const offset = (start.getUTCDay() + 6) % 7;
  const count = new Date(Date.UTC(year, m, 0)).getUTCDate();
  return Array.from({ length: 42 }, (_, i) => i < offset || i >= count + offset ? null : `${month}-${String(i - offset + 1).padStart(2, '0')}`);
}

@Injectable({ providedIn: 'root' })
export class NotificationsApiService {
  private readonly http = inject(HttpClient);
  private readonly session = inject(SESSION_GATEWAY);
  private readonly stream = inject(NotificationsStreamService);
  readonly summary = signal<NotificationSummary | null>(null);
  readonly disconnected = signal(false);
  readonly revision = signal(0);
  readonly kitchenRevision = signal('');
  readonly receptionRevision = signal('');
  readonly connected = signal(false);
  readonly unread = computed(() => this.summary()?.sinLeer ?? 0);
  private readonly userId = computed(() => this.session.user()?.id);

  constructor() {
    // Una sola suscripción compartida por campana, menú y centro. Cancela peticiones al cambiar de sesión.
    effect(onCleanup => {
      const id = this.userId();
      this.summary.set(null); this.disconnected.set(false); this.connected.set(false); this.kitchenRevision.set(''); this.receptionRevision.set('');
      if (!id || this.session.mustChangePassword?.()) return;
      let previous = '';
      let fallback: Subscription | undefined;
      const accept = (value: DeliveryState) => {
        this.kitchenRevision.set(value.revisionCocina); this.summary.set(value.resumen);
        this.receptionRevision.set(value.revisionRecepcion ?? '');
        const fingerprint = JSON.stringify(value.resumen);
        if (fingerprint !== previous) { previous = fingerprint; this.revision.update(n => n + 1); }
      };
      const sub = this.stream.connect().subscribe(event => {
          if (event.type !== 'state') {
            this.connected.set(false); this.disconnected.set(true);
            if (event.type === 'revoked') { fallback?.unsubscribe(); fallback = undefined; this.summary.set(null); this.kitchenRevision.set(''); this.receptionRevision.set(''); }
            else if (!fallback) fallback = timer(15000, 15000).pipe(exhaustMap(() => this.http.get<DeliveryState>('/api/notificaciones/estado').pipe(catchError(() => of(null)))))
              .subscribe(value => { if (value) accept(value); });
            return;
          }
          fallback?.unsubscribe(); fallback = undefined;
          this.connected.set(true); this.disconnected.set(false);
          accept(event.value);
        });
      onCleanup(() => { sub.unsubscribe(); fallback?.unsubscribe(); });
    });
  }
  count(module: string): number { return this.summary()?.modulos.find(m => m.modulo === module)?.cantidad ?? 0; }
  list(filter: { vista: NotificationView; prioridad?: string; tipo?: string; departamento?: string; fecha?: string; pagina: number }) {
    let params = new HttpParams().set('tamano', 20);
    for (const [key, value] of Object.entries(filter)) if (value !== undefined && value !== '') params = params.set(key, value);
    return this.http.get<HotelNotification[]>('/api/notificaciones', { params });
  }
  calendar(month: string) { return this.http.get<NotificationDay[]>('/api/notificaciones/calendario', { params: { mes: `${month}-01` } }); }
  read(id: number) { return this.http.put<void>(`/api/notificaciones/${id}/lectura`, {}); }
  readAll(hasta: number) { return this.http.put<void>('/api/notificaciones/lectura', { hasta }); }
  reminder(data: Reminder) { return this.http.post<number>('/api/notificaciones/recordatorios', data); }
  cancel(id: number) { return this.http.put<void>(`/api/notificaciones/recordatorios/${id}/cancelacion`, {}); }
  refresh() { return this.http.get<NotificationSummary>('/api/notificaciones/resumen'); }
  acceptSummary(value: NotificationSummary) { this.summary.set(value); this.disconnected.set(false); this.revision.update(n => n + 1); }
}
