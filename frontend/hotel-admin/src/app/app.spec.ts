import { TestBed } from '@angular/core/testing';
import { provideHttpClient } from '@angular/common/http';
import {
  HttpTestingController,
  provideHttpClientTesting,
} from '@angular/common/http/testing';
import { Router, provideRouter } from '@angular/router';
import { RouterTestingHarness } from '@angular/router/testing';
import { provideIonicAngular } from '@ionic/angular';
import { of, EMPTY } from 'rxjs';
import { NotificationsStreamService } from './features/notifications/notifications-stream.service';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { routes } from './app.routes';
import { HOTEL_MODULES } from './core/navigation/module-catalog';
import { ApiSessionService } from './core/session/api-session.service';
import { SESSION_GATEWAY } from './core/session/session-gateway';
import { LoginComponent } from './features/login/login.component';
import { ShellComponent } from './layout/shell/shell.component';
import { RoomsApiService } from './features/rooms/rooms-api.service';
import { ProfileApiService } from './features/profile/profile-api.service';
import { ReservationsApiService } from './features/reservations/reservations-api.service';

function sessionResponse(pending = false) {
  return {
    accessToken: `test.${btoa(JSON.stringify({ exp: Math.floor(Date.now() / 1000) + 900 }))}.test`,
    usuario: {
      idUsuario: 12,
      nombreUsuario: 'cuenta-prueba',
      nombre: 'Nombre Prueba',
      apellidos: 'Apellido Prueba',
      correo: 'prueba@example.test',
      activo: true,
      debeCambiarPassword: pending,
      accesoSistema: true,
      roles: [{ codigo: 'JEFE', nombre: 'Jefe General', nivelAutoridad: 100 }],
      permisos: [
        'HABITACIONES',
        'SEGURIDAD',
        'RESERVAS',
        'RECEPCION',
        'COCINA',
        'SERVICIO_HABITACION',
        'FACTURACION',
        'PLANILLA',
        'REPORTES',
        'PARQUEO',
        'LIMPIEZA',
        'MANTENIMIENTO',
        'COCTELERIA',
        'APROBACIONES',
        'CONFIGURACION',
        'COTIZACIONES',
      ].map((modulo) => ({
        modulo,
        puedeVer: true,
        puedeCrear: true,
        puedeEditar: true,
        puedeAnular: true,
      })),
    },
  };
}

describe('Sesión API y navegación hotelera', () => {
  let session: ApiSessionService;
  let http: HttpTestingController;
  beforeEach(() => {
    sessionStorage.clear();
    vi.stubGlobal(
      'matchMedia',
      vi.fn(() => ({
        matches: false,
        addEventListener: vi.fn(),
        removeEventListener: vi.fn(),
      })),
    );
    TestBed.configureTestingModule({
      providers: [
        provideRouter(routes),
        provideHttpClient(),
        provideHttpClientTesting(),
        { provide: NotificationsStreamService, useValue: { connect: () => EMPTY } },
        provideIonicAngular({ _testing: true }),
        { provide: SESSION_GATEWAY, useExisting: ApiSessionService },
        {
          provide: RoomsApiService,
          useValue: {
            catalogs: () =>
              of({
                edificios: [],
                pisos: [],
                tipos: [],
                amenidades: [],
                ubicacionesDisponibles: [],
                estados: [],
              }),
            list: () => of({ elementos: [], total: 0, pagina: 1, tamano: 12 }),
          },
        },
        {
          provide: ReservationsApiService,
          useValue: {
            list: () => of({ items: [], total: 0, pagina: 1, tamano: 15 }),
          },
        },
        {
          provide: ProfileApiService,
          useValue: {
            get: () =>
              of({
                ...sessionResponse().usuario,
                telefono: null,
                fotoUrl: null,
              }),
          },
        },
      ],
    });
    session = TestBed.inject(ApiSessionService);
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => {
    // Las pantallas de módulo consultan su API al abrirse; aquí solo se verifican las peticiones de sesión
    http.match((request) => !request.url.startsWith('/api/auth/'));
    http.verify();
    vi.useRealTimers();
    vi.unstubAllGlobals();
    sessionStorage.clear();
  });

  async function authenticate(pending = false) {
    const login = session.signIn('cuenta-prueba', 'ValorSoloParaLaPrueba9');
    http.expectOne('/api/auth/login').flush(sessionResponse(pending));
    await login;
  }

  it('redirige al login cuando la API no renueva una sesión', async () => {
    const navigation = RouterTestingHarness.create('/habitaciones');
    await vi.waitFor(() =>
      http
        .expectOne('/api/auth/refrescar')
        .flush({}, { status: 401, statusText: 'Unauthorized' }),
    );
    const harness = await navigation;
    expect(TestBed.inject(Router).url).toBe('/login');
    expect(harness.routeNativeElement?.querySelector('h2')?.textContent).toBe(
      'Inicia sesión',
    );
  });

  it('envía las credenciales a la API y abre el Dashboard con nombre y rol devueltos', async () => {
    const harness = await RouterTestingHarness.create();
    const login = await harness.navigateByUrl('/login', LoginComponent);
    login.username = 'cuenta-prueba';
    login.password = 'ValorSoloParaLaPrueba9';
    const signingIn = login.signIn();
    http.expectOne('/api/auth/login').flush(sessionResponse());
    await signingIn;
    harness.detectChanges();
    expect(TestBed.inject(Router).url).toBe('/dashboard');
    expect(
      harness.routeNativeElement?.querySelector('main h1')?.textContent,
    ).toContain('Nombre Prueba');
    // Accesos rápidos a los módulos operativos que la sesión puede abrir
    expect(
      harness.routeNativeElement?.querySelectorAll('main .shortcuts a'),
    ).toHaveLength(12);
    expect(login.password).toBe('');
  });

  it('rechaza una contraseña que la API rechaza', async () => {
    const harness = await RouterTestingHarness.create('/login');
    const login = await harness.navigateByUrl('/login', LoginComponent);
    login.username = 'cuenta-prueba';
    login.password = 'Incorrecta';
    const attempt = login.signIn();
    http
      .expectOne('/api/auth/login')
      .flush({}, { status: 401, statusText: 'Unauthorized' });
    await attempt;
    expect(session.user()).toBeNull();
    expect(TestBed.inject(Router).url).toBe('/login');
    expect(login.password).toBe('');
  });

  it('restringe una sesión pendiente a Mi perfil y mantiene denegadas las escrituras', async () => {
    await authenticate(true);
    const harness = await RouterTestingHarness.create('/habitaciones');
    expect(TestBed.inject(Router).url).toBe('/mi-perfil');
    expect(session.can('puedeEditar')).toBe(false);
    expect(harness.routeNativeElement?.querySelector('h1')?.textContent).toBe(
      'Mi perfil',
    );
  });

  it('conserva los 26 módulos, el menú y el perfil funcional sin un proveedor local', async () => {
    await authenticate();
    const harness = await RouterTestingHarness.create();
    expect(HOTEL_MODULES).toHaveLength(26);
    for (const module of HOTEL_MODULES) {
      await harness.navigateByUrl('/' + module.path);
      harness.detectChanges();
      expect(TestBed.inject(Router).url).toBe('/' + module.path);
      if (module.path === 'dashboard') {
        expect(
          harness.routeNativeElement?.querySelector('main h1')?.textContent,
        ).toContain(session.user()?.firstName);
      } else
        expect(
          harness.routeNativeElement?.querySelector('main h1')?.textContent,
        ).toBe(module.path === 'notificaciones' ? 'Centro de notificaciones' : module.label);
    }
  });

  it('cierra la sesión mediante la API y vuelve al login', async () => {
    await authenticate();
    const harness = await RouterTestingHarness.create();
    const shell = await harness.navigateByUrl('/dashboard', ShellComponent);
    const logout = shell.signOut();
    await vi.waitFor(() =>
      http.expectOne('/api/auth/cerrar-sesion').flush(null),
    );
    await logout;
    expect(session.user()).toBeNull();
    expect(TestBed.inject(Router).url).toBe('/login');
  });

  it('mantiene el saludo dinámico y el avatar de la sesión', async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date(2026, 10, 29, 11, 59, 59));
    await authenticate();
    const harness = await RouterTestingHarness.create('/dashboard');
    expect(
      harness.routeNativeElement?.querySelector('main h1')?.textContent,
    ).toContain('Buenos días');
    vi.advanceTimersByTime(1000);
    harness.detectChanges();
    expect(
      harness.routeNativeElement?.querySelector('main h1')?.textContent,
    ).toContain('Buenas tardes');
    expect(
      harness.routeNativeElement
        ?.querySelector('app-user-avatar')
        ?.textContent?.trim(),
    ).toBe('NP');
  });
});
