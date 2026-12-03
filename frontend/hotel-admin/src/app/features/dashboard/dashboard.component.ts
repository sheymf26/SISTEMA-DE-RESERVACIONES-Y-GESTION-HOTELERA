import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import {
  HOTEL_MODULES,
  canAccessModule,
} from '../../core/navigation/module-catalog';
import { ApiSessionService } from '../../core/session/api-session.service';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';
import { ApiAction } from '../../shared/action';
import { CrcPipe } from '../../shared/format';
import { GreetingComponent } from '../../shared/greeting/greeting.component';
import { IconComponent } from '../../shared/icon/icon.component';
import { UserAvatarComponent } from '../../shared/user-avatar/user-avatar.component';
import { DaySummary, ReportsApiService } from '../reports/reports-api.service';

interface Tile {
  label: string;
  value: string;
  hint?: string;
  path: string;
  tone?: 'warn' | 'bad';
}

// Módulos operativos que se ofrecen como accesos rápidos (los que tienen pantalla propia)
const QUICK = [
  'recepcion', 'reservaciones', 'check-in-check-out', 'habitaciones', 'limpieza',
  'cocina', 'servicio-a-la-habitacion', 'pagos', 'facturacion', 'nomina', 'reportes', 'usuarios-y-permisos',
];

@Component({
  selector: 'app-dashboard',
  standalone: true,
  imports: [GreetingComponent, UserAvatarComponent, RouterLink, IconComponent],
  templateUrl: './dashboard.component.html',
  styleUrl: './dashboard.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class DashboardComponent implements OnInit {
  readonly session = inject(SESSION_GATEWAY);
  private readonly api = inject(ApiSessionService);
  private readonly reports = inject(ReportsApiService);
  readonly action = new ApiAction();
  readonly summary = signal<DaySummary | null>(null);
  readonly canSeeReports = computed(() => this.api.can('puedeVer', 'REPORTES'));
  readonly shortcuts = computed(() => {
    const user = this.session.user();
    if (!user) return [];
    return QUICK.map((path) => HOTEL_MODULES.find((m) => m.path === path)!).filter(
      (m) => m && canAccessModule(m, user.roles, user.permissions),
    );
  });
  readonly tiles = computed<Tile[]>(() => {
    const s = this.summary();
    if (!s) return [];
    const crc = new CrcPipe();
    const pct = s.habitaciones ? Math.round((s.ocupadas / s.habitaciones) * 100) : 0;
    return [
      { label: 'Ocupación hoy', value: `${pct} %`, hint: `${s.ocupadas} de ${s.habitaciones} habitaciones`, path: 'edificios-y-pisos' },
      { label: 'Llegadas pendientes', value: String(s.llegadasPendientes), hint: 'Entran hoy', path: 'recepcion' },
      { label: 'Salidas pendientes', value: String(s.salidasPendientes), hint: 'Salen hoy o atrasadas', path: 'recepcion', tone: s.salidasPendientes ? 'warn' : undefined },
      { label: 'Reservas sin anticipo', value: String(s.reservasSinAnticipo), hint: 'Expiran si no se pagan', path: 'pagos', tone: s.reservasSinAnticipo ? 'warn' : undefined },
      { label: 'En limpieza', value: String(s.enLimpieza), hint: 'Habitaciones por preparar', path: 'limpieza' },
      { label: 'Pedidos en curso', value: String(s.pedidosEnCurso), hint: 'Servicio a la habitación', path: 'cocina' },
      { label: 'Facturado este mes', value: crc.transform(s.facturadoMes), path: 'reportes' },
      {
        label: 'Comprobantes con Hacienda',
        value: String(s.comprobantesSinRespuesta + s.comprobantesRechazados),
        hint: `${s.comprobantesSinRespuesta} sin respuesta · ${s.comprobantesRechazados} rechazados`,
        path: 'facturacion',
        tone: s.comprobantesRechazados ? 'bad' : undefined,
      },
    ];
  });

  ngOnInit(): void {
    if (this.canSeeReports()) void this.load();
  }

  async load(): Promise<void> {
    await this.action.run(async () => this.summary.set(await firstValueFrom(this.reports.summary())));
  }

  // Solo enlaza el indicador si el usuario puede abrir ese módulo
  canOpen(path: string): boolean {
    const user = this.session.user();
    const module = HOTEL_MODULES.find((m) => m.path === path);
    return !!user && !!module && canAccessModule(module, user.roles, user.permissions);
  }
}
