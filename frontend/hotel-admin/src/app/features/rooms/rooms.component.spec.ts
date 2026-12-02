import { provideHttpClient } from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting,
} from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { NgForm } from '@angular/forms';
import { provideIonicAngular } from '@ionic/angular';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { RoomCatalogs, RoomDto } from './models/room-api';
import { RoomEditorComponent } from './room-editor/room-editor.component';
import { RoomFiltersComponent } from './room-filters/room-filters.component';
import { RoomsComponent } from './rooms.component';

// Datos exclusivos de pruebas. La aplicación consulta siempre la API.
const type = {
  idTipoHabitacion: 7,
  nombre: 'Tipo de prueba',
  capacidadBase: 2,
  capacidadMaxima: 3,
  cantidadCamas: 1,
  tipoCama: 'QUEEN',
  precioNoche: 123,
  metrosCuadrados: null,
  descripcion: null,
  activo: true,
  amenidades: [],
};
const catalogs: RoomCatalogs = {
  edificios: [{ idEdificio: 9, codigo: 'A', nombre: 'Edificio de prueba' }],
  pisos: [{ idPiso: 12, idEdificio: 9, numero: 3 }],
  tipos: [type],
  amenidades: [],
  ubicacionesDisponibles: [],
  estados: [
    'DISPONIBLE',
    'OCUPADA',
    'LIMPIEZA',
    'MANTENIMIENTO',
    'FUERA_SERVICIO',
  ],
};
const room: RoomDto = {
  idHabitacion: 31,
  codigo: 'PRUEBA',
  idEdificio: 9,
  edificio: 'Edificio de prueba',
  idPiso: 12,
  piso: 3,
  numeroEnPiso: 1,
  tipo: type,
  estado: 'LIMPIEZA',
  activa: true,
  rowVersion: 'AAAAAAAAAAE=',
  amenidadesEspecificas: [],
  fotos: [],
};

describe('Habitaciones conectadas a API', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(),
        provideHttpClientTesting(),
        provideIonicAngular({ _testing: true }),
      ],
    });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify({ ignoreCancelled: true }));

  function load() {
    const fixture = TestBed.createComponent(RoomsComponent);
    fixture.detectChanges();
    http.expectOne('/api/habitaciones/catalogos').flush(catalogs);
    http
      .expectOne((r) => r.url === '/api/habitaciones/pagina')
      .flush({ elementos: [room], total: 1, pagina: 1, tamano: 12 });
    fixture.detectChanges();
    return fixture;
  }

  it('muestra únicamente los datos recibidos y conserva el marcador sin foto', () => {
    const fixture = load();
    const element: HTMLElement = fixture.nativeElement;
    expect(element.querySelectorAll('app-room-card')).toHaveLength(1);
    expect(element.querySelector('.room-card h2')?.textContent).toBe('PRUEBA');
    expect(element.querySelector('.photo-placeholder')).not.toBeNull();
    expect(element.querySelector('.price')?.textContent).toContain('123');
    expect(element.querySelector('.design-note')).toBeNull();
  });

  it('envía filtros y paginación al servidor, cancelando una consulta anterior', () => {
    const fixture = load();
    fixture.componentInstance.filter({
      building: 9,
      floor: 3,
      type: '',
      status: '',
    });
    const first = http.expectOne((r) => r.params.get('idEdificio') === '9');
    fixture.componentInstance.filter({
      building: 9,
      floor: 3,
      type: 7,
      status: 'LIMPIEZA',
    });
    expect(first.cancelled).toBe(true);
    const request = http.expectOne(
      (r) => r.params.get('idTipoHabitacion') === '7',
    );
    expect(request.request.params.get('piso')).toBe('3');
    expect(request.request.params.get('estado')).toBe('LIMPIEZA');
    expect(request.request.params.get('pagina')).toBe('1');
    expect(request.request.params.get('tamano')).toBe('12');
    request.flush({ elementos: [], total: 0, pagina: 1, tamano: 12 });
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('No hay habitaciones');
  });

  it('explica el error y permite volver a consultar', () => {
    const fixture = load();
    fixture.componentInstance.load();
    http
      .expectOne((r) => r.url === '/api/habitaciones/pagina')
      .flush(
        { detail: 'Conexión de prueba fallida' },
        { status: 503, statusText: 'Unavailable' },
      );
    fixture.detectChanges();
    expect(
      fixture.nativeElement.querySelector('[role="alert"]').textContent,
    ).toContain('Conexión de prueba fallida');
    fixture.componentInstance.retry();
    http.expectOne('/api/habitaciones/catalogos').flush(catalogs);
    http
      .expectOne((r) => r.url === '/api/habitaciones/pagina')
      .flush({ elementos: [], total: 0, pagina: 1, tamano: 12 });
  });

  it('informa que el inventario está completo sin abrir un registro duplicado', () => {
    const fixture = load();
    fixture.componentInstance.add();
    expect(fixture.componentInstance.mode()).toBeNull();
    expect(fixture.componentInstance.notice()).toContain(
      'No hay más ubicaciones',
    );
  });

  it('obtiene opciones reales y restablece el piso al cambiar edificio', async () => {
    const fixture = TestBed.createComponent(RoomFiltersComponent);
    fixture.componentRef.setInput('catalogs', catalogs);
    fixture.detectChanges();
    await fixture.whenStable();
    expect(
      fixture.nativeElement.querySelectorAll('#room-type option'),
    ).toHaveLength(2);
    fixture.componentInstance.setFilter('floor', 3);
    fixture.componentInstance.setFilter('building', 9);
    expect(fixture.componentInstance.filters().floor).toBe('');
  });

  it('rechaza un formulario vacío sin enviar escrituras', async () => {
    const fixture = TestBed.createComponent(RoomEditorComponent);
    fixture.componentRef.setInput('catalogs', catalogs);
    fixture.detectChanges();
    await fixture.componentInstance.save({
      invalid: true,
      control: { markAllAsTouched() {} },
    } as unknown as NgForm);
    http.expectNone((r) => r.method !== 'GET');
  });

  it('envía ROWVERSION, excluye tarifas y conserva el formulario ante un 409', async () => {
    const fixture = TestBed.createComponent(RoomEditorComponent);
    fixture.componentRef.setInput('catalogs', catalogs);
    fixture.componentRef.setInput('room', room);
    fixture.detectChanges();
    const saving = fixture.componentInstance.save({ invalid: false } as NgForm);
    const request = http.expectOne('/api/habitaciones/31');
    expect(request.request.method).toBe('PUT');
    expect(request.request.body.rowVersion).toBe(room.rowVersion);
    expect(request.request.body).not.toHaveProperty('precioNoche');
    request.flush(
      { detail: 'Otro usuario modificó la habitación.' },
      { status: 409, statusText: 'Conflict' },
    );
    await saving;
    expect(fixture.componentInstance.conflict()).toBe(true);
    expect(fixture.componentInstance.current()?.rowVersion).toBe(
      room.rowVersion,
    );
    expect(fixture.componentInstance.error()).toContain('Otro usuario');
  });

  it('oculta escrituras si el servidor no ha concedido permisos', () => {
    const fixture = load();
    expect(fixture.nativeElement.querySelector('.add-button')).toBeNull();
    TestBed.inject(ApiSessionService).permissions.set([
      {
        modulo: 'HABITACIONES',
        puedeVer: true,
        puedeCrear: true,
        puedeEditar: false,
        puedeAnular: false,
      },
    ]);
    fixture.detectChanges();
    expect(fixture.nativeElement.querySelector('.add-button')).not.toBeNull();
    expect(fixture.nativeElement.querySelector('.edit-button')).toBeNull();
  });
});
