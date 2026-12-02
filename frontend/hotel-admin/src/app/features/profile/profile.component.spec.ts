import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting,
} from '@angular/common/http/testing';
import { provideRouter } from '@angular/router';
import { signal } from '@angular/core';
import { provideIonicAngular } from '@ionic/angular';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ProfileComponent } from './profile.component';

const data = {
  idUsuario: 7,
  nombreUsuario: 'usuario-prueba',
  nombre: 'Persona de prueba',
  apellidos: 'Apellidos',
  correo: 'prueba@example.test',
  telefono: null,
  activo: true,
  debeCambiarPassword: false,
  roles: [{ codigo: 'JEFE', nombre: 'Jefe General', nivelAutoridad: 100 }],
  fotoUrl: null,
};

describe('Mi perfil conectado a API', () => {
  let http: HttpTestingController;
  const session = {
    user: signal({ id: '7', firstName: 'Persona de prueba', photoUrl: null }),
    reloadUser: vi.fn(async () => undefined),
    changePassword: vi.fn(async () => undefined),
  };
  beforeEach(() => {
    vi.clearAllMocks();
    TestBed.configureTestingModule({
      providers: [
        provideRouter([]),
        provideHttpClient(),
        provideHttpClientTesting(),
        provideIonicAngular({ _testing: true }),
        { provide: ApiSessionService, useValue: session },
      ],
    });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());

  function load() {
    const fixture = TestBed.createComponent(ProfileComponent);
    fixture.detectChanges();
    http.expectOne('/api/perfil').flush(data);
    return fixture;
  }

  it('muestra los datos de SQL recibidos sin un nombre de componente fijo', async () => {
    const fixture = load();
    await fixture.whenStable();
    fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('Persona de prueba');
    expect(fixture.nativeElement.textContent).toContain('Jefe General');
    expect(fixture.nativeElement.textContent).toContain('Cuenta activa');
  });

  it('envía únicamente los campos personales autorizados y actualiza la sesión', async () => {
    const fixture = load();
    await fixture.whenStable();
    fixture.componentInstance.personal.nombre = 'Nombre actualizado';
    const saving = fixture.componentInstance.savePersonal();
    const request = http.expectOne('/api/perfil');
    expect(request.request.method).toBe('PUT');
    expect(request.request.body).not.toHaveProperty('roles');
    expect(request.request.body).not.toHaveProperty('idUsuario');
    request.flush({ ...data, nombre: 'Nombre actualizado' });
    await saving;
    expect(session.reloadUser).toHaveBeenCalledOnce();
  });

  it('conserva el formulario cuando el nombre de usuario ya existe', async () => {
    const fixture = load();
    await fixture.whenStable();
    fixture.componentInstance.username = 'ocupado';
    const saving = fixture.componentInstance.saveUsername();
    http
      .expectOne('/api/perfil/usuario')
      .flush(
        { detail: 'Ya está registrado.' },
        { status: 409, statusText: 'Conflict' },
      );
    await saving;
    expect(fixture.componentInstance.error()).toBe('Ya está registrado.');
    expect(fixture.componentInstance.username).toBe('ocupado');
  });

  it('rechaza una confirmación distinta sin enviar credenciales', async () => {
    const fixture = load();
    await fixture.whenStable();
    fixture.componentInstance.nextPassword = 'NuevaClave9';
    fixture.componentInstance.confirmation = 'OtraClave9';
    await fixture.componentInstance.password();
    expect(session.changePassword).not.toHaveBeenCalled();
    expect(fixture.componentInstance.error()).toContain('no coincide');
  });
});
