import { IdInputDirective } from '../../../shared/input-limits.directive';
import { PhoneFieldComponent } from '../../../shared/phone-field.component';
import { contactError, identificationError, normalizeContact, normalizeId, dateRangeError, integerError, textError } from '../../../shared/validation';
import { today } from '../../../shared/format';
import { CurrencyPipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnDestroy,
  computed,
  inject,
  output,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Subscription, firstValueFrom } from 'rxjs';
import {
  ApiSessionService,
  apiError,
} from '../../../core/session/api-session.service';
import {
  AvailableType,
  Client,
  ID_TYPES,
  NewClient,
  ReservationDetail,
  addDays,
  isoDate,
} from '../models/reservation-api';
import { ReservationsApiService } from '../reservations-api.service';
import { CancellationPolicyComponent, PolicyAcceptance } from '../../../shared/cancellation-policy.component';
import { FiscalDetailsComponent } from '../../billing/fiscal-details.component';
import { InvoicePreference } from '../../billing/fiscal-api.service';

// Habitación agregada al borrador; idHabitacion null = la BD asigna una del tipo
interface DraftRoom {
  key: number;
  type: AvailableType;
  idHabitacion: number | null;
  adultos: number;
  ninos: number;
}

@Component({
  selector: 'app-reservation-create',
  standalone: true,
  imports: [IdInputDirective, PhoneFieldComponent, FormsModule, CurrencyPipe, CancellationPolicyComponent, FiscalDetailsComponent],
  templateUrl: './reservation-create.component.html',
  styleUrl: './reservation-create.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ReservationCreateComponent implements OnDestroy {
  private readonly api = inject(ReservationsApiService);
  readonly session = inject(ApiSessionService);
  readonly created = output<ReservationDetail>();
  readonly busyChange = output<boolean>();
  readonly cancel = output<void>();
  readonly idTypes = ID_TYPES;
  readonly today = today();

  // Cliente
  clientText = '';
  readonly clients = signal<Client[]>([]);
  readonly clientSearched = signal(false);
  readonly client = signal<Client | null>(null);
  readonly registering = signal(false);
  newClient: NewClient = this.emptyClient();

  // Estadía y disponibilidad
  entry = this.today;
  exit = addDays(this.today, 1);
  people = 1;
  readonly availability = signal<AvailableType[] | null>(null);
  readonly searchedRange = signal<{ entry: string; exit: string } | null>(null);
  readonly rooms = signal<DraftRoom[]>([]);
  private nextKey = 1;

  discountCode = '';
  notes = '';
  readonly policyAcceptance = signal<PolicyAcceptance | null>(null);
  readonly billingPreference = signal<InvoicePreference | null>(null);
  readonly busy = signal(false);
  readonly error = signal('');
  readonly estimate = computed(() =>
    this.rooms().reduce((sum, r) => sum + r.type.subtotalEstimado, 0),
  );
  private request?: Subscription;

  ngOnDestroy(): void {
    this.request?.unsubscribe();
  }

  searchClients(): void {
    if (this.clientText.trim().length < 2) return;
    this.request?.unsubscribe();
    this.error.set('');
    this.request = this.api.searchClients(this.clientText).subscribe({
      next: (list) => {
        this.clients.set(list);
        this.clientSearched.set(true);
      },
      error: (error) => this.error.set(apiError(error)),
    });
  }

  pick(client: Client): void {
    this.client.set(client);
    this.registering.set(false);
  }

  startRegister(): void {
    this.newClient = this.emptyClient();
    this.registering.set(true);
  }

  async register(): Promise<void> {
    const c = normalizeContact(this.newClient);
    const error = contactError(c) ?? identificationError(c.tipoIdentificacion, c.identificacion);
    if (error) {
      this.error.set(error);
      return;
    }
    await this.run(async () => {
      const { idCliente } = await firstValueFrom(
        this.api.registerClient({ ...c, identificacion: normalizeId(c.identificacion) }),
      );
      this.pick(await firstValueFrom(this.api.client(idCliente)));
    });
  }

  searchAvailability(): void {
    const error = dateRangeError(this.entry, this.exit) ?? integerError(this.people, 'Personas', 1, 8);
    if (error) {
      this.error.set(error);
      return;
    }
    this.request?.unsubscribe();
    this.error.set('');
    const range = { entry: this.entry, exit: this.exit };
    this.request = this.api
      .availability(range.entry, range.exit, this.people)
      .subscribe({
        next: (list) => {
          // Cambiar las fechas invalida las habitaciones ya elegidas
          const prev = this.searchedRange();
          if (prev && (prev.entry !== range.entry || prev.exit !== range.exit))
            this.rooms.set([]);
          this.searchedRange.set(range);
          this.availability.set(list);
        },
        error: (error) => this.error.set(apiError(error)),
      });
  }

  // Habitación ya elegida en otra fila del borrador
  taken(id: number, room: DraftRoom): boolean {
    return this.rooms().some((r) => r.key !== room.key && r.idHabitacion === id);
  }

  remaining(type: AvailableType): number {
    return type.disponibles - this.rooms().filter((r) => r.type.idTipoHabitacion === type.idTipoHabitacion).length;
  }

  add(type: AvailableType): void {
    if (this.remaining(type) <= 0 || this.rooms().length >= 10) return;
    const adults = Math.min(Math.max(1, this.people), type.capacidadMaxima);
    this.rooms.update((list) => [
      ...list,
      { key: this.nextKey++, type, idHabitacion: null, adultos: adults, ninos: 0 },
    ]);
  }

  remove(key: number): void {
    this.rooms.update((list) => list.filter((r) => r.key !== key));
  }

  // Se reemplaza el objeto para que OnPush detecte el cambio
  update(room: DraftRoom, changes: Partial<DraftRoom>): void {
    this.rooms.update((list) =>
      list.map((r) => (r.key === room.key ? { ...r, ...changes } : r)),
    );
  }

  overCapacity(room: DraftRoom): boolean {
    return !!integerError(room.adultos, 'Adultos', 1, 8) || !!integerError(room.ninos, 'Niños', 0, 7) || room.adultos + room.ninos > room.type.capacidadMaxima;
  }

  readonly valid = computed(
    () =>
      !!this.client() &&
      !!this.searchedRange() &&
      this.rooms().length > 0 &&
      !this.rooms().some((r) => this.overCapacity(r)),
  );

  async save(): Promise<void> {
    const client = this.client();
    const range = this.searchedRange();
    if (!this.valid() || !client || !range) { this.error.set('Elige cliente, fechas y habitaciones con ocupación válida.'); return; }
    if (this.entry !== range.entry || this.exit !== range.exit) { this.error.set('Las fechas cambiaron; consulta otra vez la disponibilidad antes de guardar.'); return; }
    const error = dateRangeError(range.entry, range.exit) ?? textError(this.notes, 'las observaciones', 500, false) ?? textError(this.discountCode, 'el código de descuento', 30, false);
    if (error) { this.error.set(error); return; }
    const policy = this.policyAcceptance();
    if (!policy?.acepta) { this.error.set('Confirma que has comunicado la política al huésped.'); return; }
    const facturacion = this.billingPreference();
    if (!facturacion) { this.error.set('Elige el comprobante y guarda sus datos fiscales cuando corresponda.'); return; }
    await this.run(async () => {
      const result = await firstValueFrom(
        this.api.create({
          fechaEntrada: range.entry,
          fechaSalida: range.exit,
          idCliente: client.idCliente,
          habitaciones: this.rooms().map((r) => ({
            idHabitacion: r.idHabitacion,
            idTipoHabitacion: r.type.idTipoHabitacion,
            adultos: r.adultos,
            ninos: r.ninos,
          })),
          codigoDescuento: this.discountCode.trim() || null,
          observaciones: this.notes.trim() || null,
          versionPoliticaAceptada: policy.version,
          aceptaPolitica: policy.acepta,
          facturacion,
        }),
      );
      this.created.emit(result);
    });
  }

  private async run(action: () => Promise<void>): Promise<void> {
    if (this.busy()) return;
    this.busy.set(true);
    this.busyChange.emit(true);
    this.error.set('');
    try {
      await action();
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.busy.set(false);
      this.busyChange.emit(false);
    }
  }

  private emptyClient(): NewClient {
    return {
      tipoIdentificacion: 'CEDULA',
      identificacion: '',
      nombre: '',
      apellidos: '',
      correo: '',
      telefono: '',
    };
  }
}
