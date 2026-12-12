import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { FiscalDetailsComponent } from './fiscal-details.component';
import { InvoicePreference } from './fiscal-api.service';

const data = { nombreRazonSocial: 'Prueba Fiscal', nombreComercial: null, tipoIdentificacion: 'CEDULA' as const,
  identificacion: '812345678', codigoActividad: '551001', provincia: '1', canton: '101', distrito: '10101', otrasSenas: null,
  codigoPaisTelefono: '506', telefono: '22223333', correo: 'prueba@example.invalid', versionEsperada: null };
describe('Formulario fiscal integrado', () => {
  let http: HttpTestingController;
  beforeEach(() => { TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting()] }); http = TestBed.inject(HttpTestingController); });
  afterEach(() => http.verify());
  function setup() {
    const f = TestBed.createComponent(FiscalDetailsComponent); f.componentRef.setInput('clientId', 1); f.detectChanges();
    http.expectOne('/api/territorio-fiscal').flush([{ codigo: '1', nombre: 'San José' }]); return f;
  }
  it('restablece cantón y distrito al cambiar provincia y consulta solo sus dependencias', () => {
    const f = setup(); f.componentInstance.mode = 'ELECTRONICA_SIMULADA'; f.componentInstance.modeChanged();
    http.expectOne('/api/clientes/1/datos-fiscales').flush(null);
    f.componentInstance.data = { ...data, canton: '701', distrito: '70101' }; f.componentInstance.provinceChanged();
    expect(f.componentInstance.data.canton).toBe(''); expect(f.componentInstance.data.distrito).toBe('');
    http.expectOne(r => r.url === '/api/territorio-fiscal' && r.params.get('provincia') === '1' && !r.params.has('canton')).flush([{ codigo: '101', nombre: 'San José' }]);
    f.componentInstance.data.canton = '101'; f.componentInstance.cantonChanged();
    http.expectOne(r => r.url === '/api/territorio-fiscal' && r.params.get('canton') === '101').flush([{ codigo: '10101', nombre: 'Carmen' }]);
    expect(f.componentInstance.districts()).toEqual([{ codigo: '10101', nombre: 'Carmen' }]);
  });
  it('no habilita electrónica simulada con cambios fiscales sin guardar', async () => {
    const f = setup(); const values: (InvoicePreference | null)[] = []; f.componentInstance.changed.subscribe(v => values.push(v));
    f.componentInstance.mode = 'ELECTRONICA_SIMULADA'; f.componentInstance.modeChanged();
    http.expectOne('/api/clientes/1/datos-fiscales').flush(null);
    f.componentInstance.data = { ...data }; f.componentInstance.edited(); expect(values.at(-1)).toBeNull();
    const saved = f.componentInstance.save();
    const request = http.expectOne('/api/clientes/1/datos-fiscales'); expect(request.request.method).toBe('PUT');
    request.flush({ ...data, idPerfilFiscal: 9, idCliente: 1 }); await saved;
    expect(values.at(-1)).toEqual({ modalidad: 'ELECTRONICA_SIMULADA', idPerfilFiscal: 9 });
    f.componentInstance.data.correo = 'otro@example.invalid'; f.componentInstance.edited(); expect(values.at(-1)).toBeNull();
  });
  it('cancela una consulta anterior al elegir otro cliente', () => {
    const f = setup(); f.componentInstance.mode = 'ELECTRONICA_SIMULADA'; f.componentInstance.modeChanged();
    const pending = http.expectOne('/api/clientes/1/datos-fiscales');
    f.componentRef.setInput('clientId', 2); f.detectChanges();
    expect(pending.cancelled).toBe(true); expect(f.componentInstance.mode).toBe('NORMAL'); expect(f.componentInstance.busy()).toBe(false);
  });
  it('un guardado del cliente anterior no altera la consulta pendiente del nuevo cliente', async () => {
    const f = setup(); f.componentInstance.mode = 'ELECTRONICA_SIMULADA'; f.componentInstance.modeChanged();
    http.expectOne('/api/clientes/1/datos-fiscales').flush(null);
    f.componentInstance.data = { ...data }; const saving = f.componentInstance.save();
    const oldSave = http.expectOne('/api/clientes/1/datos-fiscales');
    f.componentRef.setInput('clientId', 2); f.detectChanges();
    f.componentInstance.mode = 'ELECTRONICA_SIMULADA'; f.componentInstance.modeChanged();
    const newLoad = http.expectOne('/api/clientes/2/datos-fiscales');
    oldSave.flush({ ...data, idPerfilFiscal: 9, idCliente: 1 }); await saving;
    expect(f.componentInstance.busy()).toBe(true);
    newLoad.flush(null); expect(f.componentInstance.busy()).toBe(false); expect(f.componentInstance.data.nombreRazonSocial).toBe('');
  });
});
