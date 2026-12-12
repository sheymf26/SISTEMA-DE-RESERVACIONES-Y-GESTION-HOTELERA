import { textError, dateRangeError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { addDays, today } from '../../shared/format';
import { PagerComponent } from '../../shared/pager/pager.component';
import { FacilitiesApiService, RoomBlock } from '../facilities/facilities-api.service';
import { HousekeepingApiService } from '../housekeeping/housekeeping-api.service';
import {
  MaintenanceApiService,
  MaintenanceDetail,
  MaintenancePanel,
  MaintenanceRequest,
  PRIORITIES,
  Technician,
} from './maintenance-api.service';

type Step = 'note' | 'finish' | 'cancel' | 'assign' | 'extra' | 'blocks' | null;
const PAGE_SIZE = 20;

// Mantenimiento: solicitudes por daños en habitaciones o áreas comunes, con su bitácora de observaciones
@Component({
  selector: 'app-maintenance',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent, PagerComponent],
  templateUrl: './maintenance.component.html',
  styleUrl: './maintenance.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MaintenanceComponent implements OnInit {
  private readonly api = inject(MaintenanceApiService);
  private readonly facilities = inject(FacilitiesApiService);
  private readonly housekeeping = inject(HousekeepingApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly priorities = PRIORITIES;
  readonly pageSize = PAGE_SIZE;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly panel = signal<MaintenancePanel | null>(null);
  readonly requests = signal<MaintenanceRequest[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly detail = signal<MaintenanceDetail | null>(null);
  readonly step = signal<Step>(null);
  readonly reporting = signal(false);
  readonly technicians = signal<Technician[]>([]);
  readonly rooms = signal<{ id: number; code: string }[]>([]);
  readonly blocks = signal<RoomBlock[]>([]);
  readonly canReport = computed(() => this.session.can('puedeCrear', 'MANTENIMIENTO'));
  readonly canWork = computed(() => this.session.can('puedeEditar', 'MANTENIMIENTO'));
  readonly canAdmin = computed(() => this.session.can('puedeAnular', 'MANTENIMIENTO'));
  readonly canBlock = computed(() => this.session.can('puedeEditar'));
  // Habitación que se puede autorizar de nuevo: fuera de servicio o en mantenimiento y sin esta solicitud abierta
  readonly canAuthorize = computed(() => {
    const s = this.detail()?.solicitud;
    return (
      this.canAdmin() &&
      !!s?.idHabitacion &&
      (s.estadoHabitacion === 'FUERA_SERVICIO' || s.estadoHabitacion === 'MANTENIMIENTO') &&
      (s.estado === 'FINALIZADA' || s.estado === 'CANCELADA')
    );
  });

  // Filtros
  state = 'PENDIENTE,EN_PROCESO';
  priority = '';
  mine = false;
  // Formularios
  text = '';
  technician: number | null = null;
  room: number | null = null;
  place = '';
  priorityNew = 'MEDIA';
  outOfService = false;
  blockFrom = today();
  blockTo = addDays(today(), 1);

  ngOnInit(): void {
    void this.load();
  }

  async load(page = this.page()): Promise<void> {
    this.page.set(page);
    await this.list.run(async () => {
      const [panel, result] = await Promise.all([
        firstValueFrom(this.api.panel()),
        firstValueFrom(
          this.api.list({
            estado: this.state || null,
            prioridad: this.priority || null,
            soloAsignadasAMi: this.mine,
            pagina: page,
            tamano: PAGE_SIZE,
          }),
        ),
      ]);
      this.panel.set(panel);
      this.requests.set(result.items);
      this.total.set(result.total);
    });
  }

  async open(request: MaintenanceRequest): Promise<void> {
    this.step.set(null);
    this.form.reset();
    this.detail.set({ solicitud: request, observaciones: [] });
    await this.form.run(async () => this.detail.set(await firstValueFrom(this.api.get(request.idSolicitud))));
  }

  closeDetail(): void {
    if (this.form.busy()) return;
    this.detail.set(null);
    void this.load();
  }

  async show(step: Step): Promise<void> {
    this.form.reset();
    this.text = '';
    this.technician = this.detail()?.solicitud.idTecnico ?? null;
    this.priorityNew = 'MEDIA';
    this.outOfService = false;
    this.step.set(step);
    if (step === 'assign' && !this.technicians().length)
      await this.form.run(async () => this.technicians.set(await firstValueFrom(this.api.technicians())));
    if (step === 'blocks') {
      this.blockFrom = today();
      this.blockTo = addDays(today(), 1);
      await this.loadBlocks();
    }
  }

  async start(): Promise<void> {
    await this.act((id) => this.api.start(id), 'Reparación iniciada.');
  }

  async submitStep(): Promise<void> {
    const step = this.step();
    const text = this.text.trim();
    if (step === 'assign') {
      if (!this.technician) return this.form.fail('Elige el técnico.');
      const tech = this.technician;
      return this.act((id) => this.api.assign(id, tech), 'Técnico asignado.');
    }
    if (step === 'extra') return this.reportExtra();
    if (!text) return this.form.fail(step === 'finish' ? 'Describe el trabajo realizado.' : 'Escribe el texto.');
    if (step === 'note') return this.act((id) => this.api.note(id, text), 'Observación registrada.');
    if (step === 'finish') return this.act((id) => this.api.finish(id, text), 'Solicitud finalizada.');
    if (step === 'cancel') return this.act((id) => this.api.cancel(id, text), 'Solicitud cancelada.');
  }

  async authorize(): Promise<void> {
    const s = this.detail()?.solicitud;
    if (!s?.idHabitacion || !confirm(`¿Autorizar de nuevo ${s.habitacion}? Volverá a ofrecerse para reservar.`)) return;
    const ok = await this.form.run(
      () => firstValueFrom(this.api.authorize(s.idHabitacion!)),
      `${s.habitacion} quedó disponible otra vez.`,
    );
    if (ok) this.detail.set({ ...this.detail()!, solicitud: { ...s, estadoHabitacion: 'DISPONIBLE' } });
  }

  async startReport(): Promise<void> {
    this.form.reset();
    this.text = '';
    this.room = null;
    this.place = '';
    this.priorityNew = 'MEDIA';
    this.outOfService = false;
    this.technician = null;
    this.reporting.set(true);
    await this.form.run(async () => {
      if (this.canWork() && !this.technicians().length) this.technicians.set(await firstValueFrom(this.api.technicians()));
      if (!this.rooms().length) this.rooms.set(await this.loadRooms());
    });
  }

  async report(): Promise<void> {
    const error = textError(this.text, 'la descripción del problema', 500) ?? textError(this.place, 'la ubicación', 100, false);
    if (error) return this.form.fail(error);
    if (!this.room && !this.place.trim()) return this.form.fail('Elige la habitación o escribe la ubicación.');
    let code = '';
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(
        this.api.report({
          descripcion: this.text.trim(),
          idHabitacion: this.room,
          ubicacion: this.room ? null : this.place.trim(),
          prioridad: this.priorityNew,
          fueraDeServicio: !!this.room && this.outOfService,
          idTecnico: this.technician,
        }),
      );
      code = result.solicitud.codigoSolicitud;
    });
    if (ok) {
      this.reporting.set(false);
      await this.load(1);
      if (!this.list.error()) this.list.notice.set(`Solicitud ${code} registrada.`);
    }
  }

  async addBlock(): Promise<void> {
    const s = this.detail()?.solicitud;
    if (!s?.idHabitacion) return;
    if (!this.text.trim()) return this.form.fail('Indica el motivo del bloqueo.');
    const error = dateRangeError(this.blockFrom, this.blockTo, true) ?? textError(this.text, 'el motivo del bloqueo', 200);
    if (error) return this.form.fail(error);
    await this.form.run(async () => {
      await firstValueFrom(
        this.facilities.createBlock(s.idHabitacion!, { fechaDesde: this.blockFrom, fechaHasta: this.blockTo, motivo: this.text.trim() }),
      );
      this.text = '';
      this.blocks.set(await firstValueFrom(this.facilities.blocks(s.idHabitacion!, true)));
    }, 'Bloqueo registrado: la habitación no se ofrecerá en esas fechas.');
  }

  async cancelBlock(block: RoomBlock): Promise<void> {
    const s = this.detail()?.solicitud;
    if (!s?.idHabitacion || !confirm('¿Anular este bloqueo? La habitación volverá a ofrecerse en esas fechas.')) return;
    await this.form.run(async () => {
      await firstValueFrom(this.facilities.cancelBlock(s.idHabitacion!, block.idBloqueo));
      this.blocks.set(await firstValueFrom(this.facilities.blocks(s.idHabitacion!, true)));
    }, 'Bloqueo anulado.');
  }

  private async loadBlocks(): Promise<void> {
    const s = this.detail()?.solicitud;
    if (!s?.idHabitacion) return;
    this.blocks.set([]);
    await this.form.run(async () => this.blocks.set(await firstValueFrom(this.facilities.blocks(s.idHabitacion!, true))));
  }

  private async reportExtra(): Promise<void> {
    const origin = this.detail()?.solicitud;
    if (!origin) return;
    const error = textError(this.text, 'la descripción del problema adicional', 500);
    if (error) return this.form.fail(error);
    let code = '';
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(
        this.api.report(
          {
            descripcion: this.text.trim(),
            idHabitacion: null,
            ubicacion: null,
            prioridad: this.priorityNew,
            fueraDeServicio: !!origin.idHabitacion && this.outOfService,
            idTecnico: null,
          },
          origin.idSolicitud,
        ),
      );
      code = result.solicitud.codigoSolicitud;
    });
    if (ok) {
      this.step.set(null);
      this.form.notice.set(`Problema adicional registrado como ${code}.`);
    }
  }

  // Ejecuta una acción sobre la solicitud abierta y muestra el detalle actualizado
  private async act(work: (id: number) => ReturnType<MaintenanceApiService['get']>, message: string): Promise<void> {
    const s = this.detail()?.solicitud;
    if (!s) return;
    const ok = await this.form.run(async () => this.detail.set(await firstValueFrom(work(s.idSolicitud))), message);
    if (ok) this.step.set(null);
  }

  // Habitaciones para el reporte: del catálogo (HABITACIONES) o de limpieza (camarista)
  private async loadRooms(): Promise<{ id: number; code: string }[]> {
    if (this.session.can('puedeVer')) {
      const rooms = await firstValueFrom(this.facilities.rooms());
      return rooms.map((r) => ({ id: r.idHabitacion, code: r.codigo }));
    }
    if (this.session.can('puedeVer', 'LIMPIEZA')) {
      const rooms = await firstValueFrom(this.housekeeping.rooms(null, null));
      return rooms.items.map((r) => ({ id: r.idHabitacion, code: r.habitacion }));
    }
    return [];
  }
}
