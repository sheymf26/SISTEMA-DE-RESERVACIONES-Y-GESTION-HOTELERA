import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { RespuestaSesion, UsuarioSesion } from '../api/models';
import { olvidarLlaves } from './llaves-guardadas';

// Sesión de la app de huéspedes (origen APP): el access token vive en memoria y el refresh token
// (rotativo, 7 días) en el almacenamiento privado de la app. La API revoca todo al cambiar la contraseña.
const CLAVE_REFRESH = 'hc_refresh';

@Injectable({ providedIn: 'root' })
export class SessionService {
  private readonly http = inject(HttpClient);
  private token: string | null = null;
  private expira = 0;
  private renovacion: Promise<string | null> | null = null;
  private generacion = 0;

  private readonly usuarioActual = signal<UsuarioSesion | null>(null);
  readonly usuario = this.usuarioActual.asReadonly();
  readonly autenticado = computed(() => !!this.usuarioActual());

  async iniciar(login: string, password: string): Promise<void> {
    this.limpiar();
    const generacion = this.generacion;
    const respuesta = await firstValueFrom(this.http.post<RespuestaSesion>('/api/auth/login', {
      login: login.trim(), password, origen: 'APP', dispositivo: 'App de huéspedes',
    }));
    if (generacion === this.generacion) this.aceptar(respuesta);
  }

  // Al abrir la app: si hay refresh token guardado, se renueva la sesión sin pedir la contraseña
  async restaurar(): Promise<boolean> {
    if (this.usuarioActual()) return true;
    return !!(await this.accessToken());
  }

  async accessToken(): Promise<string | null> {
    if (this.token && Date.now() + 30000 < this.expira) return this.token;
    const refresh = localStorage.getItem(CLAVE_REFRESH);
    if (!refresh) return null;
    if (!this.renovacion) {
      const generacion = this.generacion;
      this.renovacion = firstValueFrom(this.http.post<RespuestaSesion>('/api/auth/refrescar', { refreshToken: refresh }))
        .then((respuesta) => {
          if (generacion !== this.generacion) return null;
          this.aceptar(respuesta);
          return this.token;
        })
        .catch((error: unknown) => {
          // Sin conexión o con el servidor caído se conserva la sesión guardada para reintentar;
          // solo se borra si la API rechaza el refresh token (vencido, revocado o reutilizado)
          const sinServidor = error instanceof HttpErrorResponse && (error.status === 0 || error.status >= 500);
          if (generacion === this.generacion && !sinServidor) this.limpiar();
          return null;
        })
        .finally(() => { this.renovacion = null; });
    }
    return this.renovacion;
  }

  async cerrar(): Promise<void> {
    const token = this.token && Date.now() < this.expira ? this.token : await this.accessToken();
    this.limpiar();
    if (!token) return;
    try {
      await firstValueFrom(this.http.post('/api/auth/cerrar-sesion', {}, { headers: { Authorization: `Bearer ${token}` } }));
    } catch {
      // Sin conexión la sesión local ya quedó cerrada
    }
  }

  async recargarUsuario(): Promise<void> {
    const usuario = await firstValueFrom(this.http.get<UsuarioSesion>('/api/auth/yo'));
    this.usuarioActual.set(usuario);
  }

  limpiar(): void {
    this.generacion++;
    this.token = null;
    this.expira = 0;
    localStorage.removeItem(CLAVE_REFRESH);
    olvidarLlaves();
    this.usuarioActual.set(null);
  }

  private aceptar(respuesta: RespuestaSesion): void {
    if (!respuesta.usuario.accesoApp || !respuesta.refreshToken) {
      this.limpiar();
      throw new Error('Esta cuenta no tiene acceso a la app de huéspedes.');
    }
    this.token = respuesta.accessToken;
    localStorage.setItem(CLAVE_REFRESH, respuesta.refreshToken);
    // La expiración se toma del JWT (UTC); expiraEn llega sin zona horaria
    try {
      const carga = JSON.parse(atob(respuesta.accessToken.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))) as { exp: number };
      this.expira = carga.exp * 1000;
    } catch {
      this.expira = 0;
    }
    this.usuarioActual.set(respuesta.usuario);
  }
}
