import { ChangeDetectionStrategy, Component, OnChanges, OnDestroy, OnInit, SimpleChanges, inject, input, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { OTHER_COUNTRY, PHONE_COUNTRIES } from '../../shared/phone-countries';
import { Subscription, firstValueFrom } from 'rxjs';
import { apiError } from '../../core/session/api-session.service';
import { FiscalApiService, FiscalData, InvoiceMode, InvoicePreference, TerritorialUnit, fiscalError } from './fiscal-api.service';

@Component({
  selector: 'app-fiscal-details', standalone: true, imports: [FormsModule],
  templateUrl: './fiscal-details.component.html', changeDetection: ChangeDetectionStrategy.OnPush,
  styles: [`:host{display:block}section{margin:1rem 0}label{display:grid;gap:.35rem;font-size:.9rem}fieldset{border:0;padding:0;margin:1rem 0}
    .grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:1rem}.span{grid-column:1/-1}
    input,select{font:inherit;border:1px solid var(--border);padding:.65rem;border-radius:.4rem;width:100%;min-width:0;background:white;color:var(--text)}
    .actions{display:flex;flex-wrap:wrap;gap:.65rem;margin-top:1rem}button{font:inherit;padding:.6rem;border:1px solid var(--border);background:white;color:var(--green);border-radius:.4rem}
    [role=alert]{color:#95352b}@media(max-width:600px){.grid{grid-template-columns:1fr}.span{grid-column:auto}}`],
})
export class FiscalDetailsComponent implements OnInit, OnChanges, OnDestroy {
  private readonly api = inject(FiscalApiService);
  readonly clientId = input<number | null>(null);
  readonly initial = input<InvoicePreference | null>(null);
  readonly changed = output<InvoicePreference | null>();
  readonly provinces = signal<TerritorialUnit[]>([]);
  readonly cantons = signal<TerritorialUnit[]>([]);
  readonly districts = signal<TerritorialUnit[]>([]);
  readonly error = signal(''); readonly busy = signal(false); readonly notice = signal('');
  readonly standalone = { standalone: true };
  // Hacienda pide el código de país aparte: Costa Rica 8 dígitos; otros, de 8 a 20
  readonly dialCountries = PHONE_COUNTRIES.filter((c) => c.iso !== OTHER_COUNTRY);
  knownDial(dial: string): boolean { return this.dialCountries.some((c) => c.dial === dial); }
  phoneMax(): number { return this.data.codigoPaisTelefono === '506' ? 8 : 20; }
  dialChanged(): void { this.data.telefono = this.data.telefono.slice(0, this.phoneMax()); this.edited(); }
  phoneTyped(el: HTMLInputElement): void { el.value = this.data.telefono = el.value.replace(/\D/g, '').slice(0, this.phoneMax()); this.edited(); }
  mode: InvoiceMode = 'NORMAL'; data = this.empty(); private profileId: number | null = null;
  private dirty = false; private loaded = false; private request?: Subscription; private geography?: Subscription;
  private disposed = false;
  ngOnInit(): void {
    this.api.territory().subscribe({ next: p => this.provinces.set(p), error: e => this.error.set(apiError(e)) });
  }
  ngOnChanges(changes: SimpleChanges): void {
    if (changes['clientId'] || changes['initial']) {
      this.request?.unsubscribe(); this.data = this.empty(); this.profileId = null; this.dirty = false; this.loaded = false;
      this.geography?.unsubscribe(); this.busy.set(false);
      this.mode = this.initial()?.modalidad ?? 'NORMAL'; this.error.set(''); this.notice.set('');
      this.cantons.set([]); this.districts.set([]); this.modeChanged();
    }
  }
  ngOnDestroy(): void { this.disposed = true; this.request?.unsubscribe(); this.geography?.unsubscribe(); }
  modeChanged(): void {
    if (this.mode === 'NORMAL') { this.changed.emit({ modalidad: 'NORMAL', idPerfilFiscal: null }); return; }
    this.emit();
    if (!this.loaded) this.load(this.initial()?.idPerfilFiscal);
  }
  load(version?: number | null): void {
    const client = this.clientId();
    if (!client) { this.error.set('Selecciona primero el cliente.'); this.changed.emit(null); return; }
    this.request?.unsubscribe(); this.changed.emit(null); this.busy.set(true); this.error.set('');
    this.request = this.api.profile(client, version).subscribe({
      next: p => {
        this.loaded = true; this.profileId = p?.idPerfilFiscal ?? null; this.dirty = false;
        this.data = p ? { ...p, versionEsperada: p.idPerfilFiscal } : this.empty();
        this.busy.set(false);
        if (p) this.loadGeography(p.provincia, p.canton);
        this.emit();
      },
      error: e => { this.busy.set(false); this.error.set(apiError(e)); this.changed.emit(null); },
    });
  }
  edited(): void { this.dirty = true; this.notice.set(''); this.emit(); }
  provinceChanged(): void {
    this.geography?.unsubscribe(); this.data.canton = ''; this.data.distrito = '';
    this.cantons.set([]); this.districts.set([]); this.edited();
    if (this.data.provincia) this.geography = this.api.territory(this.data.provincia).subscribe({ next: x => this.cantons.set(x), error: e => this.error.set(apiError(e)) });
  }
  cantonChanged(): void {
    this.geography?.unsubscribe(); this.data.distrito = ''; this.districts.set([]); this.edited();
    if (this.data.canton) this.geography = this.api.territory(this.data.provincia, this.data.canton).subscribe({ next: x => this.districts.set(x), error: e => this.error.set(apiError(e)) });
  }
  private loadGeography(province: string, canton: string): void {
    this.geography?.unsubscribe(); this.geography = new Subscription();
    this.geography.add(this.api.territory(province).subscribe({ next: x => this.cantons.set(x), error: e => this.error.set(apiError(e)) }));
    this.geography.add(this.api.territory(province, canton).subscribe({ next: x => this.districts.set(x), error: e => this.error.set(apiError(e)) }));
  }
  async save(): Promise<void> {
    const client = this.clientId(); if (!client || this.busy()) return;
    const message = fiscalError(this.data); if (message) { this.error.set(message); return; }
    this.busy.set(true); this.error.set('');
    try {
      const saved = await firstValueFrom(this.api.save(client, this.data));
      if (this.disposed || this.clientId() !== client) return;
      this.profileId = saved.idPerfilFiscal; this.data = { ...saved, versionEsperada: saved.idPerfilFiscal };
      this.dirty = false; this.loaded = true; this.notice.set('Datos fiscales guardados. Los comprobantes anteriores conservan sus datos históricos.');
      this.emit();
    } catch (e) { if (!this.disposed && this.clientId() === client) this.error.set(apiError(e)); }
    finally { if (!this.disposed && this.clientId() === client) this.busy.set(false); }
  }
  private emit(): void {
    this.changed.emit(this.mode === 'NORMAL' ? { modalidad: 'NORMAL', idPerfilFiscal: null }
      : this.profileId && !this.dirty ? { modalidad: 'ELECTRONICA_SIMULADA', idPerfilFiscal: this.profileId } : null);
  }
  private empty(): FiscalData {
    return { nombreRazonSocial: '', nombreComercial: null, tipoIdentificacion: 'CEDULA', identificacion: '', codigoActividad: '',
      provincia: '', canton: '', distrito: '', otrasSenas: null, codigoPaisTelefono: '506', telefono: '', correo: '', versionEsperada: null };
  }
}
