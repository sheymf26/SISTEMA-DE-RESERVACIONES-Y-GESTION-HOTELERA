import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { SessionService } from './session.service';

function respuesta(accesoApp = true) {
  return {
    accessToken: `x.${btoa(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 900 }))}.x`,
    expiraEn: '',
    refreshToken: 'REFRESH_DE_PRUEBA',
    refreshExpiraEn: '',
    usuario: {
      idUsuario: 7, nombreUsuario: 'huesped', nombre: 'Ana', apellidos: 'Prueba', correo: 'ana@example.com',
      debeCambiarPassword: false, accesoSistema: false, accesoApp,
    },
  };
}

describe('Sesión de la app de huéspedes', () => {
  let service: SessionService;
  let http: HttpTestingController;

  beforeEach(() => {
    localStorage.clear();
    TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting()] });
    service = TestBed.inject(SessionService);
    http = TestBed.inject(HttpTestingController);
  });

  afterEach(() => {
    http.verify();
    localStorage.clear();
  });

  it('inicia sesión con origen APP y guarda el refresh token', async () => {
    const login = service.iniciar(' huesped ', 'clave');
    const req = http.expectOne('/api/auth/login');
    expect(req.request.body).toMatchObject({ login: 'huesped', password: 'clave', origen: 'APP' });
    req.flush(respuesta());
    await login;
    expect(service.usuario()?.nombre).toBe('Ana');
    expect(localStorage.getItem('hc_refresh')).toBe('REFRESH_DE_PRUEBA');
  });

  it('rechaza una cuenta sin acceso de huésped', async () => {
    const login = service.iniciar('personal', 'clave');
    http.expectOne('/api/auth/login').flush(respuesta(false));
    await expect(login).rejects.toThrow('app de huéspedes');
    expect(localStorage.getItem('hc_refresh')).toBeNull();
  });

  it('renueva con el refresh token en el cuerpo y una sola petición para llamadas simultáneas', async () => {
    localStorage.setItem('hc_refresh', 'GUARDADO');
    const a = service.accessToken();
    const b = service.accessToken();
    const req = http.expectOne('/api/auth/refrescar');
    expect(req.request.body).toEqual({ refreshToken: 'GUARDADO' });
    req.flush(respuesta());
    expect(await a).toBe(await b);
    expect(service.autenticado()).toBe(true);
  });

  it('conserva la sesión guardada si no hay conexión, pero la borra si la API la rechaza', async () => {
    localStorage.setItem('hc_refresh', 'GUARDADO');
    const sinRed = service.accessToken();
    http.expectOne('/api/auth/refrescar').error(new ProgressEvent('error'), { status: 0 });
    expect(await sinRed).toBeNull();
    expect(localStorage.getItem('hc_refresh')).toBe('GUARDADO');

    const rechazada = service.accessToken();
    http.expectOne('/api/auth/refrescar').flush({ detail: 'Sesión vencida' }, { status: 401, statusText: 'Unauthorized' });
    expect(await rechazada).toBeNull();
    expect(localStorage.getItem('hc_refresh')).toBeNull();
  });
});
