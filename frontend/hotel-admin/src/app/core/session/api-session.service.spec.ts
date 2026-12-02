import { provideHttpClient } from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting,
} from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { ApiSessionService } from './api-session.service';

function response() {
  return {
    accessToken: `test.${btoa(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 900 }))}.test`,
    expiraEn: '',
    usuario: {
      idUsuario: 1,
      nombreUsuario: 'personal',
      nombre: 'Nombre de prueba',
      debeCambiarPassword: false,
      accesoSistema: true,
      permisos: [
        {
          modulo: 'HABITACIONES',
          puedeVer: true,
          puedeCrear: false,
          puedeEditar: false,
          puedeAnular: false,
        },
      ],
    },
  };
}

describe('Sesión real', () => {
  let service: ApiSessionService;
  let http: HttpTestingController;
  beforeEach(() => {
    sessionStorage.clear();
    TestBed.configureTestingModule({
      providers: [provideHttpClient(), provideHttpClientTesting()],
    });
    service = TestBed.inject(ApiSessionService);
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => {
    http.verify();
    sessionStorage.clear();
  });

  it('usa el contrato WEB y los permisos de la API sin inferir roles del nombre', async () => {
    const login = service.signIn(' personal ', 'secreta de prueba');
    const request = http.expectOne('/api/auth/login');
    expect(request.request.body).toEqual({
      login: 'personal',
      password: 'secreta de prueba',
      origen: 'WEB',
    });
    request.flush(response());
    expect(await login).toBe(true);
    expect(service.can('puedeVer')).toBe(true);
    expect(service.can('puedeEditar')).toBe(false);
    expect(service.user()?.roles).toEqual([]);
    expect(sessionStorage.getItem('accessToken')).toBeNull();
  });

  it('comparte una única renovación entre peticiones concurrentes', async () => {
    const first = service.accessToken();
    const second = service.accessToken();
    http.expectOne('/api/auth/refrescar').flush(response());
    expect(await first).toBe(await second);
  });

  it('no restaura la sesión después de una salida explícita', async () => {
    const login = service.signIn('personal', 'prueba');
    http.expectOne('/api/auth/login').flush(response());
    await login;
    const logout = service.signOut();
    await Promise.resolve();
    http.expectOne('/api/auth/cerrar-sesion').flush(null);
    await logout;
    expect(await service.restore()).toBe(false);
    expect(service.user()).toBeNull();
  });

  it('mantiene denegadas las escrituras cuando exige cambiar contraseña', async () => {
    const login = service.signIn('personal', 'prueba');
    const value = response();
    value.usuario.debeCambiarPassword = true;
    value.usuario.permisos[0].puedeEditar = true;
    http.expectOne('/api/auth/login').flush(value);
    await login;
    expect(service.can('puedeEditar')).toBe(false);
    expect(await service.restore()).toBe(true);
  });
});
