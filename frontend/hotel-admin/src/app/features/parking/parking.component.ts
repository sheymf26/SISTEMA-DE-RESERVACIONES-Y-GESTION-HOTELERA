import { textError } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { PagerComponent } from '../../shared/pager/pager.component';
import {
  INCIDENT_TYPES,
  ParkingApiService,
  ParkingIncident,
  ParkingPanel,
  ParkingReservation,
  ParkingSpace,
  ParkingStay,
  SPACE_TYPES,
  VEHICLE_TYPES,
} from './parking-api.service';

type Mode = 'entry' | 'move' | 'exit' | 'incident' | 'history' | 'spaces';
const HISTORY_SIZE = 15;

// Parqueo: espacios, vehículos de huéspedes, historial e incidentes. Sin cobros (va en la tarifa)
@Component({
  selector: 'app-parking',
  standalone: true,
  imports: [FormsModule, DatePipe, DialogComponent, PagerComponent],
  templateUrl: './parking.component.html',
  styleUrl: './parking.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ParkingComponent implements OnInit {
  private readonly api = inject(ParkingApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly spaceTypes = SPACE_TYPES;
  readonly vehicleTypes = VEHICLE_TYPES;
  readonly incidentTypes = INCIDENT_TYPES;
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly panel = signal<ParkingPanel | null>(null);
  readonly spaces = signal<ParkingSpace[]>([]);
  readonly filter = signal<'' | 'DISPONIBLE' | 'OCUPADO'>('');
  readonly mode = signal<Mode | null>(null);
  readonly current = signal<ParkingSpace | null>(null);
  readonly reservations = signal<ParkingReservation[]>([]);
  readonly stays = signal<ParkingStay[]>([]);
  readonly incidents = signal<ParkingIncident[]>([]);
  readonly historyTab = signal<'stays' | 'incidents'>('stays');
  readonly historyPage = signal(1);
  readonly historyTotal = signal(0);
  readonly historySize = HISTORY_SIZE;
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'PARQUEO'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'PARQUEO'));
  readonly canAdmin = computed(() => this.session.can('puedeAnular', 'PARQUEO'));
  readonly visible = computed(() => {
    const state = this.filter();
    return this.spaces().filter((s) => s.activo && (!state || s.estado === state));
  });
  readonly free = computed(() => this.spaces().filter((s) => s.activo && s.estado === 'DISPONIBLE'));

  // Formularios
  plate = '';
  vehicle = 'AUTOMOVIL';
  search = '';
  reservation: ParkingReservation | null = null;
  spaceId: number | null = null;
  notes = '';
  incidentType = 'DANO';
  historyPlate = '';
  spaceCode = '';
  spaceZone = '';
  spaceType = 'GENERAL';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [panel, spaces] = await Promise.all([
        firstValueFrom(this.api.panel()),
        firstValueFrom(this.api.spaces(false, this.canAdmin())),
      ]);
      this.panel.set(panel);
      this.spaces.set(spaces);
    });
  }

  open(mode: Mode, space: ParkingSpace | null = null): void {
    this.form.reset();
    this.current.set(space);
    this.plate = '';
    this.vehicle = 'AUTOMOVIL';
    this.search = '';
    this.reservation = null;
    this.reservations.set([]);
    this.spaceId = mode === 'entry' && space?.estado === 'DISPONIBLE' ? space.idEspacio : null;
    this.notes = '';
    this.incidentType = 'DANO';
    this.spaceCode = '';
    this.spaceZone = '';
    this.spaceType = 'GENERAL';
    this.mode.set(mode);
    if (mode === 'history') {
      this.historyPlate = space?.placa ?? '';
      this.historyTab.set('stays');
      void this.loadHistory(1);
    }
  }

  close(): void {
    if (!this.form.busy()) this.mode.set(null);
  }

  async findReservations(): Promise<void> {
    await this.form.run(async () => {
      const found = await firstValueFrom(this.api.reservations(this.search.trim()));
      this.reservations.set(found);
      if (!found.length) this.form.fail('No hay reservaciones confirmadas ni estadías que coincidan.');
    });
  }

  async register(): Promise<void> {
    const error = textError(this.plate, 'la placa', 20) ?? textError(this.notes, 'las observaciones', 300, false);
    if (error) return this.form.fail(error);
    if (!this.reservation) return this.form.fail('Busca y elige la reservación del huésped.');
    if (!this.spaceId) return this.form.fail('Elige un espacio libre.');
    const ok = await this.form.run(
      () =>
        firstValueFrom(
          this.api.enter({
            idEspacio: this.spaceId!,
            idReserva: this.reservation!.idReserva,
            placa: this.plate.trim().toUpperCase(),
            tipoVehiculo: this.vehicle,
            observaciones: this.notes.trim() || null,
          }),
        ),
      'Vehículo registrado.',
    );
    if (ok) this.done('Vehículo ' + this.plate.trim().toUpperCase() + ' registrado.');
  }

  async move(): Promise<void> {
    const space = this.current();
    if (!space?.idEstancia || !this.spaceId) return this.form.fail('Elige el nuevo espacio.');
    const ok = await this.form.run(() => firstValueFrom(this.api.move(space.idEstancia!, this.spaceId!)));
    if (ok) this.done(`${space.placa} pasó a otro espacio.`);
  }

  async exit(): Promise<void> {
    const space = this.current();
    if (!space?.idEstancia) return;
    const ok = await this.form.run(() => firstValueFrom(this.api.exit(space.idEstancia!, this.notes.trim() || null)));
    if (ok) this.done(`Salida de ${space.placa} registrada; el espacio ${space.codigo} quedó libre.`);
  }

  async reportIncident(): Promise<void> {
    if (!this.spaceId) return this.form.fail('Elige el espacio.');
    const error = textError(this.notes, 'la descripción del incidente', 500);
    if (error) return this.form.fail(error);
    const space = this.spaces().find((s) => s.idEspacio === this.spaceId);
    const ok = await this.form.run(() =>
      firstValueFrom(
        this.api.reportIncident({
          tipo: this.incidentType,
          descripcion: this.notes.trim(),
          idEspacio: this.spaceId,
          idEstancia: space?.idEstancia ?? null,
        }),
      ),
    );
    if (ok) this.done('Incidente reportado.');
  }

  async loadHistory(page: number): Promise<void> {
    this.historyPage.set(page);
    await this.form.run(async () => {
      if (this.historyTab() === 'stays') {
        const result = await firstValueFrom(
          this.api.history({ placa: this.historyPlate.trim(), pagina: page, tamano: HISTORY_SIZE }),
        );
        this.stays.set(result.items);
        this.historyTotal.set(result.total);
      } else {
        const result = await firstValueFrom(this.api.incidents(page, HISTORY_SIZE));
        this.incidents.set(result.items);
        this.historyTotal.set(result.total);
      }
    });
  }

  showHistoryTab(tab: 'stays' | 'incidents'): void {
    this.historyTab.set(tab);
    void this.loadHistory(1);
  }

  async createSpace(): Promise<void> {
    const error = textError(this.spaceCode, 'el código del espacio', 10) ?? textError(this.spaceZone, 'la zona', 40, false);
    if (error) return this.form.fail(error);
    if (!/^[A-Za-z0-9-]+$/.test(this.spaceCode.trim())) return this.form.fail('El código solo admite letras, números y guiones.');
    const ok = await this.form.run(async () => {
      await firstValueFrom(
        this.api.saveSpace(null, {
          codigo: this.spaceCode.trim().toUpperCase(),
          zona: this.spaceZone.trim() || null,
          tipo: this.spaceType,
          activo: true,
        }),
      );
      this.spaces.set(await firstValueFrom(this.api.spaces(false, true)));
    }, `Espacio ${this.spaceCode.trim().toUpperCase()} creado.`);
    if (ok) {
      this.spaceCode = '';
      this.spaceZone = '';
    }
  }

  async toggleSpace(space: ParkingSpace): Promise<void> {
    if (space.activo && !confirm(`¿Desactivar el espacio ${space.codigo}? No se podrá asignar hasta reactivarlo.`)) return;
    await this.form.run(async () => {
      await firstValueFrom(
        this.api.saveSpace(space.idEspacio, { codigo: space.codigo, zona: space.zona, tipo: space.tipo, activo: !space.activo }),
      );
      this.spaces.set(await firstValueFrom(this.api.spaces(false, true)));
    }, space.activo ? `Espacio ${space.codigo} desactivado.` : `Espacio ${space.codigo} activado.`);
  }

  private done(message: string): void {
    this.mode.set(null);
    void this.load().then(() => this.list.notice.set(message));
  }
}
