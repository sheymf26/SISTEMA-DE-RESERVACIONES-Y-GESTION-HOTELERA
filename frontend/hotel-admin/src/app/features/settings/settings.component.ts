import { PhoneFieldComponent } from '../../shared/phone-field.component';
import { HttpErrorResponse } from '@angular/common/http';
import { textError, phoneError, emailError, normalizePhone, dateRangeError, decimalError, integerError, validDate } from '../../shared/validation';
import { positiveMoneyError } from '../../shared/money';
import { DatePipe, DecimalPipe, NgTemplateOutlet } from '@angular/common';
import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction, humanize } from '../../shared/action';
import { announceApproval } from '../../shared/approval/approval';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe } from '../../shared/format';
import { BarApiService, CategoryArea } from '../bar/bar-api.service';
import { KitchenApiService, MenuProduct } from '../kitchen/kitchen-api.service';
import {
  CancellationPolicy,
  EmailPreference,
  HotelInfo,
  Parameter,
  Promotion,
  PromotionData,
  SERVICE_LABELS,
  Season,
  SeasonData,
  ServiceHours,
  SettingsApiService,
} from './settings-api.service';

type Tab = 'hotel' | 'reservas' | 'tarifas' | 'operacion';
const OTHER_CATEGORIES = ['SEGURIDAD', 'PLANILLA', 'CORREO', 'APROBACIONES', 'COTIZACIONES'];

// Configuración general: datos del hotel, parámetros de las reglas, horarios y correos.
// Un parámetro sensible cambiado por alguien que no es el Jefe General queda pendiente de aprobación
@Component({
  selector: 'app-settings',
  standalone: true,
  imports: [PhoneFieldComponent, FormsModule, DatePipe, DecimalPipe, NgTemplateOutlet, RouterLink, CrcPipe, DialogComponent],
  templateUrl: './settings.component.html',
  styleUrl: './settings.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class SettingsComponent implements OnInit, OnDestroy {
  private readonly api = inject(SettingsApiService);
  private readonly kitchen = inject(KitchenApiService);
  private readonly bar = inject(BarApiService);
  private readonly session = inject(ApiSessionService);
  readonly humanize = humanize;
  readonly serviceLabels = SERVICE_LABELS;
  readonly tab = signal<Tab>('hotel');
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'CONFIGURACION'));
  readonly isBoss = computed(() => (this.session.user()?.roles ?? []).includes('JEFE'));
  readonly canSeasons = computed(() => this.session.can('puedeVer'));
  readonly canEditSeasons = computed(() => this.session.can('puedeEditar'));
  readonly canPromotions = computed(() => this.session.can('puedeVer', 'RESERVAS'));
  readonly canEditPromotions = computed(() => this.session.can('puedeEditar', 'RESERVAS'));
  readonly canMenu = computed(() => this.session.can('puedeVer', 'COCINA'));
  readonly canEditAreas = computed(() => this.session.can('puedeEditar', 'COCINA'));

  readonly hotel = signal<HotelInfo | null>(null);
  readonly logoUrl = signal<string | null>(null);
  readonly parameters = signal<Parameter[]>([]);
  readonly drafts = signal<Record<string, number>>({});
  readonly policies = signal<CancellationPolicy[]>([]);
  readonly hours = signal<ServiceHours[]>([]);
  readonly emails = signal<EmailPreference[]>([]);
  readonly products = signal<MenuProduct[]>([]);
  readonly areas = signal<CategoryArea[]>([]);
  readonly seasons = signal<Season[]>([]);
  readonly promotions = signal<Promotion[]>([]);
  readonly pendingParameter = signal<Parameter | null>(null);
  readonly editingSeason = signal<Season | 'new' | null>(null);
  readonly editingPromotion = signal<Promotion | 'new' | null>(null);

  readonly reservationParams = computed(() => this.byCategory('RESERVAS', 'ABONOS'));
  readonly taxParams = computed(() => this.byCategory('IMPUESTOS'));
  readonly kitchenParams = computed(() => this.byCategory('COCINA'));
  readonly otherParams = computed(() => this.byCategory(...OTHER_CATEGORIES));

  hotelForm = { nombreHotel: '', telefono: '', correo: '', direccion: '' };
  hoursForm: Record<string, { open: string; close: string; active: boolean }> = {};
  reason = '';
  season: SeasonData = this.emptySeason();
  promotion: PromotionData = this.emptyPromotion();

  ngOnInit(): void {
    void this.load();
  }

  ngOnDestroy(): void {
    const url = this.logoUrl();
    if (url) URL.revokeObjectURL(url);
  }

  async load(): Promise<void> {
    // Cada sección usa el permiso de su propio módulo: si falta, la sección queda vacía
    const optional = <T>(enabled: boolean, work: () => Promise<T>, empty: T) =>
      enabled ? work() : Promise.resolve(empty);
    await this.list.run(async () => {
      const [hotel, parameters, hours, emails, policies, products, areas, seasons, promotions] = await Promise.all([
        firstValueFrom(this.api.hotel()).catch(error => { if (error instanceof HttpErrorResponse && error.status === 404) return null; throw error; }),
        firstValueFrom(this.api.parameters()),
        firstValueFrom(this.api.hours()),
        firstValueFrom(this.api.emails()),
        firstValueFrom(this.api.policies()),
        optional(this.canMenu(), () => firstValueFrom(this.kitchen.products(null)), [] as MenuProduct[]),
        optional(this.canMenu(), () => firstValueFrom(this.bar.categoryAreas()), [] as CategoryArea[]),
        optional(this.canSeasons(), () => firstValueFrom(this.api.seasons()), [] as Season[]),
        optional(this.canPromotions(), () => firstValueFrom(this.api.promotions()), [] as Promotion[]),
      ]);
      this.setHotel(hotel);
      this.setParameters(parameters);
      this.setHours(hours);
      this.emails.set(emails);
      this.policies.set(policies);
      this.products.set(products);
      this.areas.set(areas);
      this.seasons.set(seasons);
      this.promotions.set(promotions.filter((p) => p.clase === 'PROMOCION'));
    });
    if (this.hotel()?.tieneLogo) void this.loadLogo();
  }

  // Pestaña 1: información del hotel
  async saveHotel(): Promise<void> {
    const error = textError(this.hotelForm.nombreHotel, 'el nombre del hotel', 100) ?? phoneError(this.hotelForm.telefono) ?? emailError(this.hotelForm.correo, false) ?? textError(this.hotelForm.direccion, 'la dirección', 300, false);
    if (error) return this.form.fail(error);
    await this.form.run(async () => {
      const hotel = await firstValueFrom(
        this.api.saveHotel({
          nombreHotel: this.hotelForm.nombreHotel.trim(),
          telefono: normalizePhone(this.hotelForm.telefono),
          correo: this.hotelForm.correo.trim().toLowerCase() || null,
          direccion: this.hotelForm.direccion.trim() || null,
        }),
      );
      this.setHotel(hotel);
    }, 'Información del hotel guardada.');
  }

  async uploadLogo(event: Event): Promise<void> {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    if (!['image/jpeg', 'image/png', 'image/webp'].includes(file.type) || file.size <= 0 || file.size > 5 * 1024 * 1024) return this.form.fail('Selecciona un logotipo JPG, PNG o WebP de hasta 5 MB.');
    const ok = await this.form.run(async () => this.setHotel(await firstValueFrom(this.api.uploadLogo(file))), 'Logotipo actualizado.');
    if (ok) await this.loadLogo();
  }

  // Parámetros: los sensibles piden motivo si quien cambia no es el Jefe General
  changed(p: Parameter): boolean {
    const value = this.drafts()[p.clave];
    return value !== undefined && value !== null && Number(value) !== p.valor;
  }

  setDraft(p: Parameter, value: number): void {
    this.drafts.update((d) => ({ ...d, [p.clave]: value }));
  }

  requestSave(p: Parameter): void {
    this.form.reset();
    if (p.sensible && !this.isBoss()) {
      this.reason = '';
      this.pendingParameter.set(p);
    } else void this.saveParameter(p, null);
  }

  async saveParameter(p: Parameter, motivo: string | null): Promise<void> {
    const value = this.drafts()[p.clave];
    const error = decimalError(value, 'Valor del parámetro', 0, 999999999999, 4) ?? textError(motivo, 'el motivo', 500, false);
    if (error) return this.form.fail(error);
    if ((p.valorMinimo !== null && value < p.valorMinimo) || (p.valorMaximo !== null && value > p.valorMaximo))
      return this.form.fail(`${p.descripcion}: el valor debe estar entre ${p.valorMinimo ?? 0} y ${p.valorMaximo ?? '∞'}.`);
    let message = '';
    const ok = await this.form.run(async () => {
      const result = await firstValueFrom(this.api.saveParameter(p.clave, value, motivo));
      this.setParameters(this.parameters().map((x) => (x.clave === p.clave ? result.parametro : x)));
      if (!result.aplicado && result.idSolicitud) announceApproval(result.idSolicitud);
      message = result.aplicado ? 'Parámetro guardado; ya rige.' : 'El cambio quedó pendiente del Jefe General.';
    });
    if (ok) {
      this.pendingParameter.set(null);
      this.form.notice.set(message);
    }
  }

  // Pestaña 4: horarios y correos
  async saveHours(h: ServiceHours): Promise<void> {
    const f = this.hoursForm[h.servicio];
    if (f.active && (!f.open || !f.close)) return this.form.fail('Indica la hora de apertura y de cierre.');
    await this.form.run(async () => {
      this.setHours(
        await firstValueFrom(this.api.saveHours(h.servicio, `${f.open || '00:00'}:00`, `${f.close || '23:59'}:00`, f.active)),
      );
    }, `Horario de ${SERVICE_LABELS[h.servicio] ?? h.servicio} guardado.`);
  }

  async toggleEmail(e: EmailPreference): Promise<void> {
    await this.form.run(
      async () => this.emails.set(await firstValueFrom(this.api.saveEmail(e.tipo, !e.activa))),
      `${e.descripcion}: ${e.activa ? 'ya no se envía' : 'se enviará'} el correo.`,
    );
  }

  async setArea(a: CategoryArea, area: string): Promise<void> {
    await this.form.run(async () => {
      await firstValueFrom(this.bar.setCategoryArea(a.idCategoria, area));
      this.areas.update((list) => list.map((x) => (x.idCategoria === a.idCategoria ? { ...x, area } : x)));
    }, `${a.nombre} la prepara ${area === 'BAR' ? 'el bar' : 'la cocina'}.`);
  }

  // Pestaña 3: temporadas y promociones (endpoints existentes)
  editSeason(s: Season | 'new'): void {
    this.form.reset();
    this.season = s === 'new' ? this.emptySeason() : { nombre: s.nombre, tipo: s.tipo, fechaInicio: s.fechaInicio, fechaFin: s.fechaFin, porcentajeAjuste: s.porcentajeAjuste };
    this.editingSeason.set(s);
  }

  async saveSeason(): Promise<void> {
    const s = this.editingSeason();
    if (!s) return;
    const error = textError(this.season.nombre, 'el nombre de temporada', 60) ?? dateRangeError(this.season.fechaInicio, this.season.fechaFin, true) ?? decimalError(this.season.porcentajeAjuste, 'Ajuste de temporada', -90, 200);
    if (error) return this.form.fail(error);
    if ((this.season.tipo === 'ALTA' && this.season.porcentajeAjuste <= 0) || (this.season.tipo === 'BAJA' && this.season.porcentajeAjuste >= 0)) return this.form.fail('Temporada alta requiere ajuste positivo y temporada baja negativo.');
    const ok = await this.form.run(async () => {
      await firstValueFrom(this.api.saveSeason(s === 'new' ? null : s.idTemporada, { ...this.season, nombre: this.season.nombre.trim() }));
      this.seasons.set(await firstValueFrom(this.api.seasons()));
    });
    if (ok) {
      this.editingSeason.set(null);
      this.form.notice.set('Temporada guardada.');
    }
  }

  async toggleSeason(s: Season): Promise<void> {
    await this.form.run(async () => {
      await firstValueFrom(this.api.setSeasonActive(s.idTemporada, !s.activa));
      this.seasons.set(await firstValueFrom(this.api.seasons()));
    }, `Temporada ${s.activa ? 'desactivada' : 'activada'}.`);
  }

  editPromotion(p: Promotion | 'new'): void {
    this.form.reset();
    this.promotion =
      p === 'new'
        ? this.emptyPromotion()
        : {
            codigo: p.codigo, nombre: p.nombre, clase: p.clase, tipo: p.tipo, valor: p.valor, aplicaA: p.aplicaA,
            fechaInicio: p.fechaInicio, fechaFin: p.fechaFin, idTemporada: p.idTemporada, minNoches: p.minNoches, usosMaximos: p.usosMaximos,
          };
    this.editingPromotion.set(p);
  }

  async savePromotion(): Promise<void> {
    const p = this.editingPromotion();
    if (!p) return;
    const d = this.promotion;
    const error = textError(d.nombre, 'el nombre de promoción', 80) ?? positiveMoneyError(d.valor) ?? textError(d.codigo, 'el código de promoción', 30, false) ?? (d.fechaInicio && d.fechaFin ? dateRangeError(d.fechaInicio, d.fechaFin, true) : (d.fechaInicio && !validDate(d.fechaInicio) || d.fechaFin && !validDate(d.fechaFin) ? 'Indica fechas válidas.' : null)) ?? (d.minNoches != null ? integerError(d.minNoches, 'Noches mínimas', 1, 60) : null) ?? (d.usosMaximos != null ? integerError(d.usosMaximos, 'Usos máximos', 1, 2147483647) : null);
    if (error) return this.form.fail(error);
    if (d.tipo === 'PORCENTAJE' && d.valor > 100) return this.form.fail('El descuento porcentual no puede superar 100 %.');
    const data: PromotionData = {
      ...this.promotion,
      nombre: this.promotion.nombre.trim(),
      codigo: this.promotion.codigo?.trim().toUpperCase() || null,
      fechaInicio: this.promotion.fechaInicio || null,
      fechaFin: this.promotion.fechaFin || null,
      minNoches: this.promotion.minNoches ?? null,
      usosMaximos: this.promotion.usosMaximos ?? null,
    };
    const ok = await this.form.run(async () => {
      await firstValueFrom(this.api.savePromotion(p === 'new' ? null : p.idDescuento, data));
      this.promotions.set((await firstValueFrom(this.api.promotions())).filter((x) => x.clase === 'PROMOCION'));
    });
    if (ok) {
      this.editingPromotion.set(null);
      this.form.notice.set('Promoción guardada.');
    }
  }

  async togglePromotion(p: Promotion): Promise<void> {
    await this.form.run(async () => {
      await firstValueFrom(this.api.setPromotionActive(p.idDescuento, !p.activo));
      this.promotions.set((await firstValueFrom(this.api.promotions())).filter((x) => x.clase === 'PROMOCION'));
    }, `Promoción ${p.activo ? 'desactivada' : 'activada'}.`);
  }

  private byCategory(...categories: string[]): Parameter[] {
    return this.parameters().filter((p) => categories.includes(p.categoria ?? ''));
  }

  private setHotel(hotel: HotelInfo | null): void {
    this.hotel.set(hotel);
    this.hotelForm = {
      nombreHotel: hotel?.nombreHotel ?? '',
      telefono: hotel?.telefono ?? '',
      correo: hotel?.correo ?? '',
      direccion: hotel?.direccion ?? '',
    };
  }

  private setParameters(parameters: Parameter[]): void {
    this.parameters.set(parameters);
    this.drafts.set(Object.fromEntries(parameters.map((p) => [p.clave, p.valor])));
  }

  private setHours(hours: ServiceHours[]): void {
    this.hours.set(hours);
    this.hoursForm = Object.fromEntries(
      hours.map((h) => [h.servicio, { open: h.horaApertura?.slice(0, 5) ?? '', close: h.horaCierre?.slice(0, 5) ?? '', active: h.activo }]),
    );
  }

  private async loadLogo(): Promise<void> {
    try {
      const blob = await firstValueFrom(this.api.logo());
      const previous = this.logoUrl();
      if (previous) URL.revokeObjectURL(previous);
      this.logoUrl.set(URL.createObjectURL(blob));
    } catch {
      this.logoUrl.set(null);
    }
  }

  private emptySeason(): SeasonData {
    return { nombre: '', tipo: 'ALTA', fechaInicio: '', fechaFin: '', porcentajeAjuste: 10 };
  }

  private emptyPromotion(): PromotionData {
    return {
      codigo: '', nombre: '', clase: 'PROMOCION', tipo: 'PORCENTAJE', valor: 10, aplicaA: 'HOSPEDAJE',
      fechaInicio: null, fechaFin: null, idTemporada: null, minNoches: null, usosMaximos: null,
    };
  }
}
