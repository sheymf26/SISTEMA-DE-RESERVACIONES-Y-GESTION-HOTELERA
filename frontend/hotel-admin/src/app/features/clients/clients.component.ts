import { IdInputDirective } from '../../shared/input-limits.directive';
import { PhoneFieldComponent } from '../../shared/phone-field.component';
import { contactError, identificationError, normalizeContact, normalizeId } from '../../shared/validation';
import { DatePipe } from '@angular/common';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, PhonePipe } from '../../shared/format';
import {
  Client,
  ID_TYPES,
  NewClient,
  RESERVATION_STATUS_LABELS,
  ReservationSummary,
} from '../reservations/models/reservation-api';
import { ReservationDetailComponent } from '../reservations/reservation-detail/reservation-detail.component';
import { ReservationsApiService } from '../reservations/reservations-api.service';

type Mode = 'new' | 'client' | 'reservation' | null;

// Clientes del hotel: búsqueda, registro en recepción, contacto e historial de reservaciones
@Component({
  selector: 'app-clients',
  standalone: true,
  imports: [IdInputDirective, PhoneFieldComponent, FormsModule, DatePipe, CrcPipe, PhonePipe, DialogComponent, ReservationDetailComponent],
  templateUrl: './clients.component.html',
  styleUrl: './clients.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ClientsComponent implements OnInit {
  private readonly api = inject(ReservationsApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly idTypes = ID_TYPES;
  readonly labels = RESERVATION_STATUS_LABELS;
  readonly clients = signal<Client[]>([]);
  readonly selected = signal<Client | null>(null);
  readonly history = signal<ReservationSummary[]>([]);
  readonly reservationId = signal<number | null>(null);
  readonly mode = signal<Mode>(null);
  readonly detailBusy = signal(false);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'RESERVAS'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'RESERVAS'));
  text = '';
  draft: NewClient = this.empty();

  ngOnInit(): void {
    void this.search();
  }

  async search(): Promise<void> {
    await this.list.run(async () =>
      this.clients.set(await firstValueFrom(this.api.searchClients(this.text))),
    );
  }

  create(): void {
    this.draft = this.empty();
    this.form.reset();
    this.mode.set('new');
  }

  async open(client: Client): Promise<void> {
    this.selected.set(client);
    this.draft = { ...client, telefono: client.telefono ?? '' };
    this.form.reset();
    this.history.set([]);
    this.mode.set('client');
    await this.form.run(async () => {
      const page = await firstValueFrom(
        this.api.list({ estado: '', desde: '', hasta: '', texto: '', idCliente: client.idCliente }, 1, 50),
      );
      this.history.set(page.items);
    });
  }

  async register(): Promise<void> {
    const c = normalizeContact(this.draft);
    const error = contactError(c) ?? identificationError(c.tipoIdentificacion, c.identificacion);
    if (error) return this.form.fail(error);
    this.draft = normalizeContact({ ...c, identificacion: normalizeId(c.identificacion) });
    const ok = await this.form.run(async () => {
      const { idCliente } = await firstValueFrom(
        this.api.registerClient({ ...c, identificacion: normalizeId(c.identificacion) }),
      );
      this.text = normalizeId(c.identificacion);
      await this.search();
      const client = this.clients().find((x) => x.idCliente === idCliente);
      if (client) await this.open(client);
    });
    if (ok && this.mode() === 'new') this.mode.set(null);
  }

  async saveContact(): Promise<void> {
    const client = this.selected();
    const c = normalizeContact(this.draft);
    if (!client) return;
    const error = contactError(c);
    if (error) return this.form.fail(error);
    this.draft = normalizeContact(c);
    await this.form.run(async () => {
      const value = {
        nombre: c.nombre.trim(),
        apellidos: c.apellidos.trim(),
        correo: c.correo.trim(),
        telefono: c.telefono?.trim() || null,
      };
      await firstValueFrom(this.api.updateContact(client.idCliente, value));
      const updated = { ...client, ...value };
      this.selected.set(updated);
      this.clients.update((list) => list.map((x) => (x.idCliente === client.idCliente ? updated : x)));
    }, 'Datos de contacto actualizados.');
  }

  openReservation(item: ReservationSummary): void {
    this.reservationId.set(item.idReserva);
    this.mode.set('reservation');
  }

  close(): void {
    const client = this.selected();
    // Al cerrar una reservación se vuelve a la ficha del cliente
    if (this.mode() === 'reservation' && client) void this.open(client);
    else this.mode.set(null);
  }

  private empty(): NewClient {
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
