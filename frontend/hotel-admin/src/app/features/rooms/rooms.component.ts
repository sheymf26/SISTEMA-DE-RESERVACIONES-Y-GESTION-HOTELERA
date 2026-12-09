import {
  ChangeDetectionStrategy,
  Component,
  OnDestroy,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { IonModal } from '@ionic/angular';
import { Subscription } from 'rxjs';
import {
  ApiSessionService,
  apiError,
} from '../../core/session/api-session.service';
import { IconComponent } from '../../shared/icon/icon.component';
import { RoomCardData } from './models/room';
import {
  ApiRoomFilters,
  EMPTY_API_FILTERS,
  RoomCatalogs,
  RoomDto,
} from './models/room-api';
import { RoomCardComponent } from './room-card/room-card.component';
import { RoomDetailsComponent } from './room-details/room-details.component';
import { RoomEditorComponent } from './room-editor/room-editor.component';
import { RoomFiltersComponent } from './room-filters/room-filters.component';
import { RoomRatesComponent } from './room-rates/room-rates.component';
import { RoomsApiService } from './rooms-api.service';

@Component({
  selector: 'app-rooms',
  standalone: true,
  imports: [
    RoomCardComponent,
    RoomFiltersComponent,
    RoomEditorComponent,
    RoomDetailsComponent,
    RoomRatesComponent,
    IonModal,
    IconComponent,
  ],
  templateUrl: './rooms.component.html',
  styleUrl: './rooms.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomsComponent implements OnInit, OnDestroy {
  private readonly api = inject(RoomsApiService);
  readonly session = inject(ApiSessionService);
  readonly filters = signal<ApiRoomFilters>(EMPTY_API_FILTERS);
  readonly catalogs = signal<RoomCatalogs | null>(null);
  readonly rooms = signal<RoomDto[]>([]);
  readonly page = signal(1);
  readonly total = signal(0);
  readonly loading = signal(false);
  readonly error = signal('');
  readonly notice = signal('');
  readonly selected = signal<RoomDto | null>(null);
  readonly mode = signal<'details' | 'edit' | 'create' | null>(null);
  readonly busy = signal(false);
  readonly detailLoading = signal(false);
  readonly rates = signal(false);
  readonly pages = computed(() => Math.max(1, Math.ceil(this.total() / 12)));
  private request?: Subscription;
  private catalogRequest?: Subscription;
  private detailRequest?: Subscription;
  private dirty = false;

  ngOnInit(): void {
    this.loadCatalogs();
    this.load();
  }

  ngOnDestroy(): void {
    this.request?.unsubscribe();
    this.catalogRequest?.unsubscribe();
    this.detailRequest?.unsubscribe();
  }

  loadCatalogs(): void {
    this.catalogRequest?.unsubscribe();
    this.catalogRequest = this.api.catalogs().subscribe({
      next: (value) => this.catalogs.set(value),
      error: (error) => this.error.set(apiError(error)),
    });
  }

  load(): void {
    this.request?.unsubscribe();
    this.loading.set(true);
    this.error.set('');
    this.request = this.api.list(this.filters(), this.page()).subscribe({
      next: (response) => {
        this.rooms.set(response.elementos);
        this.total.set(response.total);
        this.loading.set(false);
        if (this.page() > this.pages()) {
          this.page.set(this.pages());
          this.load();
        }
      },
      error: (error) => {
        this.loading.set(false);
        this.error.set(apiError(error));
        this.rooms.set([]);
      },
    });
  }

  filter(value: ApiRoomFilters): void {
    this.filters.set(value);
    this.page.set(1);
    this.load();
  }

  paginate(delta: number): void {
    this.page.update((p) => p + delta);
    this.load();
  }

  retry(): void {
    this.loadCatalogs();
    this.load();
  }

  add(): void {
    const catalog = this.catalogs();
    if (!catalog) {
      this.notice.set('Carga los catálogos antes de registrar una habitación.');
      return;
    }
    if (!catalog.ubicacionesDisponibles.length) {
      this.notice.set(
        'El inventario está completo. No hay más ubicaciones disponibles para registrar habitaciones.',
      );
      return;
    }
    this.selected.set(null);
    this.mode.set('create');
  }

  open(room: RoomDto, mode: 'edit' | 'details'): void {
    this.detailRequest?.unsubscribe();
    this.detailLoading.set(true);
    this.error.set('');
    this.detailRequest = this.api.get(room.idHabitacion).subscribe({
      next: (value) => {
        this.selected.set(value);
        this.mode.set(mode);
        this.detailLoading.set(false);
      },
      error: (error) => {
        this.error.set(apiError(error));
        this.detailLoading.set(false);
      },
    });
  }

  saved(room: RoomDto): void {
    this.dirty = true;
    this.rooms.update((rooms) =>
      rooms.map((h) => (h.idHabitacion === room.idHabitacion ? room : h)),
    );
    this.notice.set(`Los cambios de ${room.codigo} se guardaron.`);
  }

  close(): void {
    this.mode.set(null);
    this.busy.set(false);
    if (this.dirty) {
      this.dirty = false;
      this.loadCatalogs();
      this.load();
    }
  }

  card(room: RoomDto): RoomCardData {
    return {
      id: String(room.idHabitacion),
      code: room.codigo,
      typeName: room.tipo.nombre,
      buildingName: room.edificio,
      floor: room.piso,
      guestCapacity: room.tipo.capacidadMaxima,
      pricePerNight: room.tipo.precioNoche,
      currency: 'CRC',
      status: room.estado,
      photoUrl:
        (room.fotos.find((f) => f.esPrincipal) ?? room.fotos[0])?.url ?? null,
    };
  }
}
