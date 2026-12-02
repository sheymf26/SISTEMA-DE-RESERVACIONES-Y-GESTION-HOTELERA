import { CurrencyPipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  computed,
  inject,
  input,
  output,
  signal,
  OnInit,
} from '@angular/core';
import { FormsModule, NgForm } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import {
  ApiSessionService,
  apiError,
} from '../../../core/session/api-session.service';
import { RoomCatalogs, RoomDto } from '../models/room-api';
import { RoomStatus, ROOM_STATUS_LABELS } from '../models/room';
import {
  PhotoEditorComponent,
  emptyPhotoDraft,
} from '../photo-editor/photo-editor.component';
import { RoomsApiService } from '../rooms-api.service';

@Component({
  selector: 'app-room-editor',
  imports: [FormsModule, CurrencyPipe, PhotoEditorComponent],
  templateUrl: './room-editor.component.html',
  styleUrl: './room-editor.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomEditorComponent implements OnInit {
  private readonly api = inject(RoomsApiService);
  readonly session = inject(ApiSessionService);
  readonly room = input<RoomDto | null>(null);
  readonly catalogs = input.required<RoomCatalogs>();
  readonly saved = output<RoomDto>();
  readonly busyChange = output<boolean>();
  readonly close = output<void>();
  readonly current = signal<RoomDto | null>(null);
  readonly draft = signal(emptyPhotoDraft());
  readonly busy = signal(false);
  readonly error = signal('');
  readonly conflict = signal(false);
  readonly labels = ROOM_STATUS_LABELS;
  readonly building = signal(0);
  readonly floor = signal(0);
  readonly typeId = signal(0);
  number = 0;
  active = true;
  state: RoomStatus = 'DISPONIBLE';
  amenities: number[] = [];
  readonly selectedType = computed(() =>
    this.catalogs().tipos.find((t) => t.idTipoHabitacion === this.typeId()),
  );
  readonly floors = computed(() =>
    this.catalogs().pisos.filter((p) => p.idEdificio === this.building()),
  );
  readonly numbers = computed(() =>
    this.catalogs()
      .ubicacionesDisponibles.filter((u) => u.idPiso === this.floor())
      .map((u) => u.numeroEnPiso),
  );

  ngOnInit(): void {
    const room = this.room();
    this.current.set(room);
    if (!room) return;
    this.building.set(room.idEdificio);
    this.floor.set(room.idPiso);
    this.number = room.numeroEnPiso;
    this.typeId.set(room.tipo.idTipoHabitacion);
    this.active = room.activa;
    this.state = room.estado;
    this.amenities = room.amenidadesEspecificas.map((a) => a.idAmenidad);
  }

  toggleAmenity(id: number, event: Event): void {
    this.amenities = (event.target as HTMLInputElement).checked
      ? [...this.amenities, id]
      : this.amenities.filter((a) => a !== id);
  }

  async save(form: NgForm): Promise<void> {
    if (
      form.invalid ||
      !this.typeId() ||
      (!this.current() &&
        (!this.building() || !this.floor() || !this.number)) ||
      this.busy() ||
      this.conflict()
    ) {
      form.control.markAllAsTouched();
      return;
    }
    this.busy.set(true);
    this.busyChange.emit(true);
    this.error.set('');
    let attributesSaved = false;
    try {
      const current = this.current();
      const values = {
        idTipoHabitacion: this.typeId(),
        estado: this.state,
        amenidades: this.amenities,
      };
      let result = current
        ? await firstValueFrom(
            this.api.edit(current.idHabitacion, {
              ...values,
              activa: this.active,
              rowVersion: current.rowVersion,
            }),
          )
        : await firstValueFrom(
            this.api.create({
              ...values,
              idEdificio: this.building(),
              idPiso: this.floor(),
              numeroEnPiso: this.number,
            }),
          );
      attributesSaved = true;
      this.current.set(result);
      this.saved.emit(result);
      const principal = this.draft().principal;
      for (const id of [...this.draft().removed]) {
        if (result.fotos.some((f) => f.idFoto === id))
          result = await firstValueFrom(this.api.photo(result, id, true));
        this.current.set(result);
        this.saved.emit(result);
        this.draft.update((d) => ({
          ...d,
          removed: d.removed.filter((n) => n !== id),
        }));
      }
      for (const photo of [...this.draft().added]) {
        result = await firstValueFrom(
          this.api.upload(result, photo.file, principal === photo.key),
        );
        this.current.set(result);
        this.saved.emit(result);
        this.draft.update((d) => ({
          ...d,
          added: d.added.filter((p) => p.key !== photo.key),
        }));
      }
      if (principal?.startsWith('existing:')) {
        const id = Number(principal.slice(9));
        if (result.fotos.some((p) => p.idFoto === id && !p.esPrincipal)) {
          result = await firstValueFrom(this.api.photo(result, id, false));
          this.current.set(result);
          this.saved.emit(result);
        }
      }
      this.close.emit();
    } catch (error) {
      this.conflict.set((error as { status?: number }).status === 409);
      this.error.set(
        (attributesSaved
          ? 'Los datos de la habitación se guardaron; la galería quedó incompleta. '
          : '') + apiError(error),
      );
    } finally {
      this.busy.set(false);
      this.busyChange.emit(false);
    }
  }
}
