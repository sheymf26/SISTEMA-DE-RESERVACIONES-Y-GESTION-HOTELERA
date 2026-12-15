import { PhoneFieldComponent } from '../../shared/phone-field.component';
import { dateRangeError, textError, integerError, phoneError, emailError, normalizePhone } from '../../shared/validation';
import { DatePipe, DecimalPipe, NgTemplateOutlet } from '@angular/common';
import { HttpClient } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize, tone } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe, addDays, today } from '../../shared/format';
import { PagerComponent } from '../../shared/pager/pager.component';
import { CancellationPolicyComponent, PolicyAcceptance } from '../../shared/cancellation-policy.component';
import { FiscalDetailsComponent } from '../billing/fiscal-details.component';
import { InvoicePreference } from '../billing/fiscal-api.service';
import { Client } from '../reservations/models/reservation-api';
import { ReservationsApiService } from '../reservations/reservations-api.service';
import { SettingsApiService } from '../settings/settings-api.service';
import { blobToDataUrl, quoteDocument } from './quote-print';
import { QuoteData, QuoteDetail, QuotePanel, QuoteSummary, QuotesApiService } from './quotes-api.service';

interface RoomType {
  idTipoHabitacion: number;
  nombre: string;
  capacidadMaxima: number;
  precioNoche: number;
}
interface Service {
  idProducto: number;
  nombre: string;
  precio: number;
  categoria: string;
}
interface RoomLine {
  idTipoHabitacion: number | null;
  cantidad: number;
  adultos: number;
  ninos: number;
}
const PAGE_SIZE = 15;

// Cotizaciones: propuesta de precio que no bloquea habitaciones; al convertirla se crea la reservación PENDIENTE
@Component({
  selector: 'app-quotes',
  standalone: true,
  imports: [PhoneFieldComponent, FormsModule, DatePipe, DecimalPipe, NgTemplateOutlet, CrcPipe, DialogComponent, PagerComponent, CancellationPolicyComponent, FiscalDetailsComponent],
  templateUrl: './quotes.component.html',
  styleUrl: './quotes.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class QuotesComponent implements OnInit, OnDestroy {
  readonly policyAcceptance = signal<PolicyAcceptance | null>(null);
  readonly billingPreference = signal<InvoicePreference | null>(null);
  private readonly api = inject(QuotesApiService);
  private readonly reservations = inject(ReservationsApiService);
  private readonly settings = inject(SettingsApiService);
  private readonly http = inject(HttpClient);
  private readonly router = inject(Router);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly tone = tone;
  readonly pageSize = PAGE_SIZE;
  readonly minDate = today();
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly calc = new ApiAction();
  readonly panel = signal<QuotePanel | null>(null);
  readonly quotes = signal<QuoteSummary[]>([]);
  readonly total = signal(0);
  readonly page = signal(1);
  readonly detail = signal<QuoteDetail | null>(null);
  readonly editing = signal<number | 'new' | null>(null);
  readonly preview = signal<QuoteDetail | null>(null);
  readonly roomTypes = signal<RoomType[]>([]);
  readonly services = signal<Service[]>([]);
  readonly clients = signal<Client[]>([]);
  readonly step = signal<'reject' | 'convert' | null>(null);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'COTIZACIONES'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'COTIZACIONES'));
  readonly canConvert = computed(() => this.canEdit() && this.session.can('puedeCrear', 'RESERVAS'));
  readonly canSearchClients = computed(() => this.session.can('puedeVer', 'RESERVAS'));
  state = '';
  text = '';
  // Formulario
  clientMode: 'registered' | 'new' = 'registered';
  clientSearch = '';
  client: Client | null = null;
  prospect = { nombre: '', telefono: '', correo: '' };
  entry = addDays(today(), 7);
  exit = addDays(today(), 9);
  rooms: RoomLine[] = [];
  extras: { idProducto: number | null; cantidad: number }[] = [];
  code = '';
  notes = '';
  reason = '';
  private timer?: ReturnType<typeof setTimeout>;
  private calcVersion = 0;

  ngOnInit(): void {
    void this.load(1);
  }

  ngOnDestroy(): void {
    clearTimeout(this.timer);
  }

  async load(page = this.page()): Promise<void> {
    this.page.set(page);
    await this.list.run(async () => {
      const [panel, result] = await Promise.all([
        firstValueFrom(this.api.panel()),
        firstValueFrom(this.api.list({ estado: this.state || null, texto: this.text.trim() || null, pagina: page, tamano: PAGE_SIZE })),
      ]);
      this.panel.set(panel);
      this.quotes.set(result.items);
      this.total.set(result.total);
    });
  }

  async open(quote: QuoteSummary): Promise<void> {
    this.form.reset();
    this.step.set(null);
    this.detail.set(null);
    const ok = await this.list.run(async () => this.detail.set(await firstValueFrom(this.api.get(quote.idCotizacion))));
    if (!ok) this.detail.set(null);
  }

  // Crear o editar: carga los catálogos públicos (tipos de habitación y menú)
  async edit(detail: QuoteDetail | null): Promise<void> {
    this.form.reset();
    this.calc.reset();
    this.preview.set(null);
    const q = detail?.cotizacion;
    this.clientMode = q && !q.idCliente ? 'new' : 'registered';
    this.client = null;
    this.clients.set([]);
    this.clientSearch = '';
    this.prospect = { nombre: q?.nombreCliente ?? '', telefono: q?.telefono ?? '', correo: q?.correo ?? '' };
    this.entry = q?.fechaEntrada?.slice(0, 10) ?? addDays(today(), 7);
    this.exit = q?.fechaSalida?.slice(0, 10) ?? addDays(today(), 9);
    this.rooms = detail?.habitaciones.map((h) => ({ idTipoHabitacion: h.idTipoHabitacion, cantidad: h.cantidad, adultos: h.adultos, ninos: h.ninos })) ?? [
      { idTipoHabitacion: null, cantidad: 1, adultos: 2, ninos: 0 },
    ];
    this.extras = detail?.servicios.map((s) => ({ idProducto: s.idProducto, cantidad: s.cantidad })) ?? [];
    this.code = '';
    this.notes = q?.observaciones ?? '';
    this.detail.set(null);
    this.editing.set(q ? q.idCotizacion : 'new');
    await this.form.run(async () => {
      if (!this.roomTypes().length || !this.services().length) {
        const [types, menu] = await Promise.all([
          firstValueFrom(this.http.get<RoomType[]>('/api/catalogo/tipos-habitacion')),
          firstValueFrom(this.http.get<{ nombre: string; productos: Omit<Service, 'categoria'>[] }[]>('/api/menu')),
        ]);
        this.roomTypes.set(types);
        this.services.set(menu.flatMap((c) => c.productos.map((p) => ({ ...p, categoria: c.nombre }))));
      }
      if (q?.idCliente && this.canSearchClients()) {
        this.client = await firstValueFrom(this.reservations.client(q.idCliente));
        if (this.client) this.clients.set([this.client]);
      }
    });
    this.changed();
  }

  async findClients(): Promise<void> {
    if (this.clientSearch.trim().length < 2) return this.form.fail('Escribe al menos 2 letras del nombre, cédula o correo.');
    await this.form.run(async () => {
      const found = await firstValueFrom(this.reservations.searchClients(this.clientSearch));
      this.clients.set(found);
      if (!found.length) this.form.fail('No se encontraron clientes. Puedes cotizar como cliente nuevo.');
    });
  }

  addRoom(): void {
    this.rooms = [...this.rooms, { idTipoHabitacion: null, cantidad: 1, adultos: 2, ninos: 0 }];
  }

  removeRoom(index: number): void {
    this.rooms = this.rooms.filter((_, i) => i !== index);
    this.changed();
  }

  addExtra(): void {
    this.extras = [...this.extras, { idProducto: null, cantidad: 1 }];
  }

  removeExtra(index: number): void {
    this.extras = this.extras.filter((_, i) => i !== index);
    this.changed();
  }

  // Cálculo en vivo: espera a que se deje de escribir y descarta respuestas viejas
  changed(): void {
    clearTimeout(this.timer);
    this.calcVersion++;
    this.preview.set(null);
    this.timer = setTimeout(() => void this.calculate(), 450);
  }

  async calculate(): Promise<void> {
    const data = this.data(false);
    if (!data) {
      this.preview.set(null);
      return;
    }
    // La API exige un cliente aun para calcular; el cálculo no guarda nada, así que basta un nombre provisional
    if (!data.idCliente && !data.nombreCliente) data.nombreCliente = 'Cliente';
    const version = ++this.calcVersion;
    const out: { result?: QuoteDetail } = {};
    await this.calc.run(async () => {
      out.result = await firstValueFrom(this.api.calculate(data));
    });
    if (version === this.calcVersion) this.preview.set(out.result ?? null);
  }

  async save(): Promise<void> {
    const id = this.editing();
    const data = this.data(true);
    if (!data || id === null) return;
    const out: { saved?: QuoteDetail } = {};
    const ok = await this.form.run(async () => {
      out.saved = await firstValueFrom(this.api.save(id === 'new' ? null : id, data));
    });
    const detail = out.saved;
    if (ok && detail) {
      this.editing.set(null);
      await this.load(id === 'new' ? 1 : this.page());
      this.detail.set(detail);
      this.form.notice.set(id === 'new' ? `Cotización ${detail.cotizacion.codigoCotizacion} creada.` : 'Cotización actualizada con las tarifas vigentes.');
    }
  }

  async reject(): Promise<void> {
    const q = this.detail()?.cotizacion;
    if (!q) return;
    if (!this.reason.trim()) return this.form.fail('Indica el motivo.');
    const ok = await this.form.run(async () => this.detail.set(await firstValueFrom(this.api.reject(q.idCotizacion, this.reason.trim()))), 'Cotización rechazada.');
    if (ok) {
      this.step.set(null);
      void this.load();
    }
  }

  startConvert(): void {
    this.policyAcceptance.set(null);
    this.billingPreference.set(null);
    this.form.reset();
    this.clientSearch = '';
    this.clients.set([]);
    this.client = null;
    this.step.set('convert');
  }

  // La reservación queda PENDIENTE: se abre para cobrar el anticipo antes de que expire
  async convert(): Promise<void> {
    const q = this.detail()?.cotizacion;
    if (!q) return;
    const idCliente = q.idCliente ?? this.client?.idCliente ?? null;
    if (!idCliente) return this.form.fail('Elige el cliente registrado al que quedará la reservación.');
    const policy = this.policyAcceptance();
    if (!policy?.acepta) return this.form.fail('Confirma que has comunicado la política al huésped.');
    const facturacion = this.billingPreference();
    if (!facturacion) return this.form.fail('Elige el comprobante y guarda sus datos fiscales cuando corresponda.');
    let reservation = 0;
    const ok = await this.form.run(async () => {
      reservation = (await firstValueFrom(this.api.convert(q.idCotizacion, q.idCliente ? null : idCliente, policy, facturacion))).idReserva;
    });
    if (ok) {
      this.detail.set(null);
      await this.router.navigate(['/reservaciones'], { queryParams: { id: reservation, origen: 'cotizacion' } });
    }
  }

  // Vista imprimible con el logotipo y los datos del hotel (Guardar como PDF desde el navegador)
  async print(detail: QuoteDetail): Promise<void> {
    const win = window.open('', '_blank');
    if (!win) return this.form.fail('El navegador bloqueó la ventana: permite las ventanas emergentes para este sitio.');
    win.document.write('<p style="font-family:sans-serif">Preparando la cotización…</p>');
    const hotel = await firstValueFrom(this.settings.hotel()).catch(() => null);
    const logo = hotel?.tieneLogo
      ? await firstValueFrom(this.settings.logo()).then(blobToDataUrl).catch(() => null)
      : null;
    win.document.open();
    win.document.write(quoteDocument(detail, hotel, logo));
    win.document.close();
  }

  closeDetail(): void {
    if (!this.form.busy()) this.detail.set(null);
  }

  closeEditor(): void {
    if (this.form.busy()) return;
    clearTimeout(this.timer);
    this.editing.set(null);
  }

  private data(validate: boolean): QuoteData | null {
    const fail = (message: string) => {
      if (validate) this.form.fail(message);
      return null;
    };
    const dateError = dateRangeError(this.entry, this.exit);
    if (dateError) return fail(dateError);
    const rooms = this.rooms;
    if (rooms.length > 20 || rooms.some(r => integerError(r.idTipoHabitacion, 'Tipo de habitación', 1, 2147483647) || integerError(r.cantidad, 'Habitaciones', 1, 20) || integerError(r.adultos, 'Adultos', 1, 8) || integerError(r.ninos, 'Niños', 0, 7) || r.adultos + r.ninos > (this.roomTypes().find(t => t.idTipoHabitacion === r.idTipoHabitacion)?.capacidadMaxima ?? 8))) return fail('Revisa tipos, cantidades enteras y capacidad de las habitaciones.');
    if (this.extras.length > 30 || this.extras.some(e => integerError(e.idProducto, 'Servicio', 1, 2147483647) || integerError(e.cantidad, 'Cantidad de servicio', 1, 500))) return fail('Elige cada servicio y una cantidad entera entre 1 y 500.');
    if (!rooms.length) return fail('Agrega al menos un tipo de habitación.');
    const registered = this.clientMode === 'registered';
    if (validate && registered && !this.client) return fail('Busca y elige el cliente, o cotiza como cliente nuevo.');
    if (validate && !registered && !this.prospect.nombre.trim()) return fail('Indica el nombre del cliente.');
    if (validate && !registered && !this.prospect.telefono.trim() && !this.prospect.correo.trim())
      return fail('Indica un teléfono o un correo para enviar la cotización.');
    const contact = textError(this.prospect.nombre, 'el nombre del cliente o empresa', 160, validate && !registered) ?? phoneError(this.prospect.telefono) ?? emailError(this.prospect.correo, false);
    if (!registered && contact) return fail(contact);
    const error = textError(this.notes, 'las observaciones', 500, false) ?? textError(this.code, 'el código', 30, false);
    if (error) return fail(error);
    const extras = this.extras;
    return {
      fechaEntrada: this.entry,
      fechaSalida: this.exit,
      habitaciones: rooms.map((r) => ({ idTipoHabitacion: r.idTipoHabitacion!, cantidad: r.cantidad, adultos: r.adultos, ninos: r.ninos })),
      idCliente: registered ? (this.client?.idCliente ?? null) : null,
      nombreCliente: registered ? null : this.prospect.nombre.trim() || null,
      telefono: registered ? null : normalizePhone(this.prospect.telefono),
      correo: registered ? null : this.prospect.correo.trim().toLowerCase() || null,
      servicios: extras.length ? extras.map((e) => ({ idProducto: e.idProducto!, cantidad: e.cantidad })) : null,
      codigoDescuento: this.code.trim().toUpperCase() || null,
      observaciones: this.notes.trim() || null,
    };
  }
}
