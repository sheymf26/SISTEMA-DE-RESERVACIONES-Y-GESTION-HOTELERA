import { TestBed } from '@angular/core/testing';
import { signal } from '@angular/core';
import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { provideRouter } from '@angular/router';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../core/session/api-session.service';
import { NotificationsApiService } from './notifications/notifications-api.service';
import { ClientsComponent } from './clients/clients.component';
import { EmployeesComponent } from './payroll/employees.component';
import { PayrollComponent } from './payroll/payroll.component';
import { MenuComponent } from './kitchen/menu.component';
import { OrdersBoardComponent } from './kitchen/orders-board.component';
import { SettingsComponent } from './settings/settings.component';
import { ReservationCreateComponent } from './reservations/reservation-create/reservation-create.component';
import { QuotesComponent } from './quotes/quotes.component';
import { RoomRatesComponent } from './rooms/room-rates/room-rates.component';

describe('Los formularios rechazan entradas inválidas antes de escribir', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting(), provideRouter([]),
      { provide: ApiSessionService, useValue: { can: () => true, user: signal({ id: '12', roles: ['JEFE'] }) } },
      { provide: NotificationsApiService, useValue: { kitchenRevision: signal(''), receptionRevision: signal('') } }] });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => { http.verify(); vi.useRealTimers(); });
  const person = { tipoIdentificacion: 'CEDULA' as const, identificacion: '812345678', nombre: 'María', apellidos: 'O’Connor', correo: 'prueba@example.invalid', telefono: '22223333' };
  it.each([{ nombre: 'Persona123' }, { identificacion: '123' }, { correo: 'incorrecto' }, { telefono: '123' }])('cliente inválido permanece abierto y no se envía: %o', async change => {
    const c = TestBed.createComponent(ClientsComponent).componentInstance; c.create(); c.draft = { ...person, ...change }; await c.register();
    expect(c.mode()).toBe('new'); expect(c.form.error()).not.toBe(''); expect(c.form.notice()).toBe(''); http.expectNone(r => r.method !== 'GET');
  });
  it('empleado con salario excesivo recibe un error de límite, sin crear usuario ni empleado', async () => {
    const c = TestBed.createComponent(EmployeesComponent).componentInstance; c.person = person; c.job = { idPuesto: 1, tipoSalario: 'MENSUAL', montoSalario: 1e14, cuentaIBAN: null, fechaIngreso: '2026-12-11' }; await c.register(); expect(c.form.error()).toContain('límite'); http.expectNone(() => true);
  });
  it('normaliza los datos enviados y conserva el formulario si el backend rechaza un duplicado', async () => {
    const c = TestBed.createComponent(ClientsComponent).componentInstance; c.create(); c.draft = { ...person, identificacion: '8-1234-5678', nombre: ' María  José ', telefono: '+506 (2222)-3333', correo: ' Persona@Example.Invalid ' };
    const saving = c.register(); const request = http.expectOne('/api/clientes');
    expect(request.request.body.identificacion).toBe('812345678'); expect(request.request.body.nombre).toBe('María José'); expect(request.request.body.telefono).toBe('+50622223333'); expect(request.request.body.correo).toBe('persona@example.invalid');
    request.flush({ detail: 'La identificación ya está registrada.' }, { status: 409, statusText: 'Conflict' }); await saving;
    expect(c.mode()).toBe('new'); expect(c.form.error()).toBe('La identificación ya está registrada.'); expect(c.form.notice()).toBe(''); expect(c.draft.nombre).toBe('María José');
  });
  it.each([1.5, -1, Infinity])('el menú rechaza existencias inválidas sin truncarlas: %s', async stock => {
    const c = TestBed.createComponent(MenuComponent).componentInstance; c.editProduct('new'); c.product = { idCategoria: 1, nombre: 'Café 2', descripcion: null, precio: 1500, minutosPreparacion: 5, stock, codigoCabys: null, disponible: true }; c.stockControl = true;
    await c.saveProduct(); expect(c.product.stock).toBe(stock); expect(c.form.error()).toContain('Existencias'); expect(c.editingProduct()).toBe('new'); http.expectNone(() => true);
  });
  it('el menú conserva números válidos en nombres comerciales pero rechaza precios con más de dos decimales', async () => {
    const c = TestBed.createComponent(MenuComponent).componentInstance; c.editProduct('new'); c.product = { idCategoria: 1, nombre: 'Combo 2', descripcion: null, precio: 1500.001, minutosPreparacion: 5, stock: null, codigoCabys: null, disponible: true }; await c.saveProduct(); expect(c.form.error()).toContain('dos decimales'); http.expectNone(() => true);
  });
  it('el pedido no recorta silenciosamente una cantidad acumulada superior a 50', () => {
    const c = TestBed.createComponent(OrdersBoardComponent).componentInstance; const product = { idProducto: 1, idCategoria: 1, categoria: 'Prueba', nombre: 'Café', descripcion: null, precio: 1500, minutosPreparacion: 5, stock: null, codigoCabys: null, disponible: true };
    c.products.set([product]); c.cart.set([{ product, cantidad: 45 }]); c.product = 1; c.quantity = 10; c.addItem(); expect(c.cart()[0].cantidad).toBe(45); expect(c.form.error()).toContain('entero');
  });
  it('un ajuste de planilla negativo o excesivo no se envía', async () => {
    const c = TestBed.createComponent(PayrollComponent).componentInstance;
    // Solo necesita los identificadores para entrar al método; nunca se consulta ni escribe una planilla real.
    c.adjusting.set({ idPlanillaDetalle: 1 } as NonNullable<ReturnType<typeof c.adjusting>>); c.payroll.set({ resumen: { idPlanilla: 1 } } as NonNullable<ReturnType<typeof c.payroll>>);
    c.adjust = { bonificaciones: Infinity, impuestoRenta: 0, otrasDeducciones: 0 }; await c.saveAdjust(); expect(c.form.error()).toContain('numérico'); http.expectNone(() => true);
  });
  it('un parámetro vacío no se convierte en cero', async () => {
    const c = TestBed.createComponent(SettingsComponent).componentInstance; c.drafts.set({ PRUEBA: null as unknown as number }); await c.saveParameter({ clave: 'PRUEBA' } as Parameters<typeof c.saveParameter>[0], null); expect(c.form.error()).toContain('número válido'); http.expectNone(() => true);
  });
  it('configuración diferencia un fallo de conexión de catálogos vacíos', async () => {
    const c = TestBed.createComponent(SettingsComponent).componentInstance; const load = c.load(); const requests = http.match(() => true); expect(requests.length).toBeGreaterThan(3);
    requests.forEach((r, i) => i === 1 ? r.flush(null, { status: 503, statusText: 'Unavailable' }) : r.flush(r.request.url.endsWith('/hotel') ? null : []));
    await load; expect(c.list.error()).toContain('disponible temporalmente');
  });
  it('configuración no anuncia datos inexistentes cuando falló la carga', async () => {
    const f = TestBed.createComponent(SettingsComponent); f.detectChanges();
    http.match(() => true).forEach((r, i) => i === 1 ? r.flush(null, { status: 503, statusText: 'Unavailable' }) : r.flush([]));
    await vi.waitFor(() => expect(f.componentInstance.list.busy()).toBe(false)); f.detectChanges();
    expect(f.nativeElement.textContent).toContain('disponible temporalmente');
    expect(f.nativeElement.textContent).not.toContain('todavía no se ha registrado');
    f.componentInstance.tab.set('tarifas'); f.detectChanges();
    expect(f.nativeElement.textContent).not.toContain('Sin promociones.'); expect(f.nativeElement.textContent).not.toContain('Sin temporadas.');
  });
  it('no guarda una reserva con fechas editadas después de revisar disponibilidad', async () => {
    const c = TestBed.createComponent(ReservationCreateComponent).componentInstance; c.client.set({ idCliente: 1 } as NonNullable<ReturnType<typeof c.client>>); c.searchedRange.set({ entry: '2026-12-20', exit: '2026-12-22' }); c.rooms.set([{ key: 1, type: { idTipoHabitacion: 1, capacidadMaxima: 2 }, idHabitacion: null, adultos: 1, ninos: 0 }] as ReturnType<typeof c.rooms>); c.entry = '2026-12-21'; c.exit = '2026-12-22'; await c.save(); expect(c.error()).toContain('consulta otra vez'); http.expectNone(() => true);
  });
  it('no consulta disponibilidad para personas fraccionarias', () => {
    const c = TestBed.createComponent(ReservationCreateComponent).componentInstance; c.people = 1.5; c.searchAvailability(); expect(c.error()).toContain('entero'); http.expectNone(() => true);
  });
  it('cotización no omite silenciosamente una línea incompleta o servicio negativo', async () => {
    const c = TestBed.createComponent(QuotesComponent).componentInstance; c.editing.set('new'); c.rooms = [{ idTipoHabitacion: 1, cantidad: 1, adultos: 1, ninos: 0 }]; c.extras = [{ idProducto: 1, cantidad: -1 }]; await c.save(); expect(c.form.error()).toContain('servicio'); http.expectNone(() => true);
  });
  it('las tarifas validan también el precio adicional y no permiten NaN', async () => {
    const c = TestBed.createComponent(RoomRatesComponent).componentInstance; c.night = 15000; c.extra = NaN; await c.save({} as Parameters<typeof c.save>[0]); expect(c.action.error()).toContain('numérico'); http.expectNone(() => true);
  });
});
