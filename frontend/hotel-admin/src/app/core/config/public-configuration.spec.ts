import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { firstValueFrom } from 'rxjs';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { HttpClient } from '@angular/common/http';
import { Router } from '@angular/router';
import { ApiSessionService } from '../session/api-session.service';
import { apiInterceptor } from '../session/api.interceptor';
import { apiEndpointInterceptor } from './api-endpoint.interceptor';
import { ApiActivityService } from '../pwa/api-activity.service';
import { PUBLIC_CONFIG_ENVIRONMENT, PublicConfigurationService, validateApiBaseUrl } from './public-configuration.service';

afterEach(() => vi.unstubAllGlobals());

describe('Configuración pública de la API', () => {
  function setup(development = false, native = false) {
    TestBed.configureTestingModule({
      providers: [
        { provide: PUBLIC_CONFIG_ENVIRONMENT, useValue: { development, native } },
        provideHttpClient(withInterceptors([apiInterceptor, apiEndpointInterceptor])),
        provideHttpClientTesting(),
        { provide: ApiSessionService, useValue: { accessToken: async () => 'token-unitario', clear: vi.fn() } },
        { provide: Router, useValue: { navigate: vi.fn() } },
      ],
    });
    return TestBed.inject(PublicConfigurationService);
  }

  it('conserva /api local sin consultar configuración de publicación', async () => {
    const fetch = vi.fn();
    vi.stubGlobal('fetch', fetch);
    const config = setup(true);
    await config.initialize();
    expect(config.resolve('/api/auth/login')).toBe('/api/auth/login');
    expect(fetch).not.toHaveBeenCalled();
  });

  it('dirige login y archivos al único destino HTTPS con credenciales y sin caché SW', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({
      ok: true, json: async () => ({ apiBaseUrl: 'https://backend.example/api' }),
    }));
    const config = setup();
    await config.initialize();
    const http = TestBed.inject(HttpClient);
    const controller = TestBed.inject(HttpTestingController);
    const response = firstValueFrom(http.post('/api/auth/login', { login: 'prueba' }));
    const activity = TestBed.inject(ApiActivityService);
    expect(activity.pendingWrites()).toBe(1);
    const request = controller.expectOne('https://backend.example/api/auth/login');
    expect(request.request.withCredentials).toBe(true);
    expect(request.request.headers.get('ngsw-bypass')).toBe('true');
    request.flush({});
    await response;
    expect(activity.pendingWrites()).toBe(0);
    expect(config.resolve('/api/perfil/foto?v=referencia')).toBe('https://backend.example/api/perfil/foto?v=referencia');
    controller.verify();
  });

  it('rechaza una publicación sin API y muestra un error claro sin enviar solicitudes', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({
      ok: true, json: async () => ({ apiBaseUrl: null }),
    }));
    const config = setup();
    await config.initialize();
    await expect(firstValueFrom(TestBed.inject(HttpClient).get('/api/habitaciones/pagina')))
      .rejects.toMatchObject({ status: 503, error: { detail: expect.stringContaining('todavía no está configurada') } });
    TestBed.inject(HttpTestingController).expectNone('/api/habitaciones/pagina');
  });

  it('conserva el JWT al dirigir una operación protegida hacia la API pública', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({
      ok: true, json: async () => ({ apiBaseUrl: 'https://backend.example/api' }),
    }));
    const config = setup();
    await config.initialize();
    const response = firstValueFrom(TestBed.inject(HttpClient).get('/api/perfil'));
    await Promise.resolve();
    const controller = TestBed.inject(HttpTestingController);
    const request = controller.expectOne('https://backend.example/api/perfil');
    expect(request.request.headers.get('Authorization')).toBe('Bearer token-unitario');
    expect(request.request.withCredentials).toBe(true);
    request.flush({});
    await response;
    controller.verify();
  });

  it('Android no interpreta /api como el servidor del dispositivo', async () => {
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({
      ok: true, json: async () => ({ apiBaseUrl: '/api' }),
    }));
    const config = setup(false, true);
    await config.initialize();
    expect(() => config.resolve('/api/auth/login')).toThrow('Android necesita');
  });

  it('no admite secretos, HTTP, localhost ni credenciales en la configuración pública', async () => {
    for (const value of [
      'http://backend.example/api', 'https://localhost/api', 'https://127.0.0.1/api',
      'https://usuario:clave@backend.example/api', 'https://backend.example/api?clave=privada',
    ]) expect(() => validateApiBaseUrl(value)).toThrow();
    vi.stubGlobal('fetch', vi.fn().mockResolvedValue({
      ok: true, json: async () => ({ apiBaseUrl: 'https://backend.example/api', Jwt: 'no-permitido' }),
    }));
    const config = setup();
    await config.initialize();
    expect(() => config.resolve('/api/auth/login')).toThrow('solo admite');
  });

  it('no modifica solicitudes ajenas a /api ni les envía credenciales', async () => {
    setup(true);
    const response = firstValueFrom(TestBed.inject(HttpClient).get('/icons/hotel.svg'));
    const controller = TestBed.inject(HttpTestingController);
    const request = controller.expectOne('/icons/hotel.svg');
    expect(request.request.withCredentials).toBe(false);
    expect(request.request.headers.has('ngsw-bypass')).toBe(false);
    expect(request.request.headers.has('Authorization')).toBe(false);
    request.flush({});
    await response;
    controller.verify();
  });
});
