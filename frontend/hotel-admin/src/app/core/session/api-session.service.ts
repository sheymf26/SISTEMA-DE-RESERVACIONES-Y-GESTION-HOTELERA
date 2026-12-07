import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Injectable, inject, signal } from '@angular/core';
import { firstValueFrom, TimeoutError } from 'rxjs';
import { SessionUser } from '../models/user';
import { SessionGateway } from './session-gateway';

export interface ModulePermission {
  modulo: string;
  puedeVer: boolean;
  puedeCrear: boolean;
  puedeEditar: boolean;
  puedeAnular: boolean;
}
interface SessionResponse {
  accessToken: string;
  expiraEn: string;
  usuario: {
    idUsuario: number;
    nombreUsuario: string;
    nombre: string;
    debeCambiarPassword: boolean;
    accesoSistema: boolean;
    permisos: ModulePermission[];
    apellidos?: string;
    correo?: string;
    activo?: boolean;
    roles?: { codigo: string; nombre: string; nivelAutoridad: number }[];
    fotoUrl?: string | null;
  };
}

@Injectable({ providedIn: 'root' })
export class ApiSessionService implements SessionGateway {
  private readonly http = inject(HttpClient);
  private readonly currentUser = signal<SessionUser | null>(null);
  private token: string | null = null;
  private expires = 0;
  private renewal: Promise<string | null> | null = null;
  private generation = 0;
  private avatarUrl: string | null = null;
  readonly user = this.currentUser.asReadonly();
  readonly permissions = signal<ModulePermission[]>([]);
  readonly mustChangePassword = signal(false);

  async signIn(username: string, password: string): Promise<boolean> {
    this.clear();
    const generation = this.generation;
    const response = await firstValueFrom(
      this.http.post<SessionResponse>('/api/auth/login', {
        login: username.trim(),
        password,
        origen: 'WEB',
      }),
    );
    if (generation !== this.generation) return false;
    sessionStorage.removeItem('hotel_signed_out');
    this.accept(response);
    return !!this.user();
  }

  async restore(): Promise<boolean> {
    if (sessionStorage.getItem('hotel_signed_out')) return false;
    if (this.user()) return true;
    return !!(await this.accessToken());
  }

  async accessToken(): Promise<string | null> {
    if (sessionStorage.getItem('hotel_signed_out')) return null;
    if (this.token && Date.now() + 30000 < this.expires) return this.token;
    if (!this.renewal) {
      const generation = this.generation;
      this.renewal = firstValueFrom(
        this.http.post<SessionResponse>('/api/auth/refrescar', {}),
      )
        .then((response) => {
          if (generation !== this.generation) return null;
          this.accept(response);
          return this.token;
        })
        .catch(() => {
          if (generation === this.generation) this.clear();
          return null;
        })
        .finally(() => {
          this.renewal = null;
        });
    }
    return this.renewal;
  }

  // Sin módulo se consulta HABITACIONES (pantalla original)
  can(
    action: 'puedeVer' | 'puedeCrear' | 'puedeEditar' | 'puedeAnular',
    module = 'HABITACIONES',
  ): boolean {
    return (
      !this.mustChangePassword() &&
      this.permissions().some((p) => p.modulo === module && p[action])
    );
  }

  async changePassword(
    current: string,
    next: string,
    confirmation = next,
  ): Promise<void> {
    await firstValueFrom(
      this.http.post(
        '/api/auth/cambiar-password',
        {
          passwordActual: current,
          passwordNueva: next,
          confirmacion: confirmation,
        },
        { headers: { Authorization: `Bearer ${this.token}` } },
      ),
    );
    this.clear();
  }

  async signOut(): Promise<void> {
    const token = await this.accessToken();
    sessionStorage.setItem('hotel_signed_out', 'true');
    this.clear();
    if (token) {
      try {
        await firstValueFrom(
          this.http.post(
            '/api/auth/cerrar-sesion',
            {},
            {
              headers: { Authorization: `Bearer ${token}` },
            },
          ),
        );
      } catch {
        // El navegador conserva la salida explícita aunque el servidor esté desconectado.
      }
    }
  }

  clear(): void {
    if (this.avatarUrl) URL.revokeObjectURL(this.avatarUrl);
    this.avatarUrl = null;
    this.generation++;
    this.token = null;
    this.expires = 0;
    this.currentUser.set(null);
    this.permissions.set([]);
    this.mustChangePassword.set(false);
  }

  private accept(response: SessionResponse): void {
    if (!response.usuario.accesoSistema) {
      this.clear();
      return;
    }
    this.token = response.accessToken;
    // ASP.NET usa DateTime local sin zona: el JWT aporta una expiración UTC inequívoca.
    try {
      this.expires =
        (
          JSON.parse(
            atob(
              response.accessToken
                .split('.')[1]
                .replace(/-/g, '+')
                .replace(/_/g, '/'),
            ),
          ) as { exp: number }
        ).exp * 1000;
    } catch {
      this.expires = 0;
    }
    this.acceptUser(response.usuario);
  }

  async reloadUser(): Promise<void> {
    const token = await this.accessToken();
    const user = await firstValueFrom(
      this.http.get<SessionResponse['usuario']>('/api/auth/yo', {
        headers: { Authorization: `Bearer ${token}` },
      }),
    );
    this.acceptUser(user);
  }

  private acceptUser(user: SessionResponse['usuario']): void {
    this.permissions.set(user.permisos);
    this.mustChangePassword.set(user.debeCambiarPassword);
    this.currentUser.set({
      id: String(user.idUsuario),
      username: user.nombreUsuario,
      firstName: user.nombre,
      roles: (user.roles ?? []).map((role) => role.codigo),
      roleLabel:
        (user.roles ?? []).map((role) => role.nombre).join(', ') ||
        'Cuenta autenticada',
      permissions: user.permisos,
    });
    if (user.fotoUrl?.startsWith('/api/perfil/foto?'))
      void this.loadAvatar(user.fotoUrl);
  }

  private async loadAvatar(url: string): Promise<void> {
    const generation = this.generation;
    try {
      const blob = await firstValueFrom(
        this.http.get(url, {
          responseType: 'blob',
          headers: { Authorization: `Bearer ${this.token}` },
        }),
      );
      if (generation !== this.generation) return;
      if (this.avatarUrl) URL.revokeObjectURL(this.avatarUrl);
      this.avatarUrl = URL.createObjectURL(blob);
      this.currentUser.update((user) =>
        user ? { ...user, photoUrl: this.avatarUrl } : null,
      );
    } catch {
      /* El avatar muestra iniciales si falta el archivo. */
    }
  }
}

export function apiError(error: unknown): string {
  const timeout = 'La solicitud tardó demasiado. Intenta nuevamente.';
  if (error instanceof TimeoutError) return timeout;
  if (error instanceof HttpErrorResponse) {
    if (error.status === 408 || error.status === 504 ||
        (error.status === 0 && error.error?.type === 'timeout')) return timeout;
    if (error.status === 0)
      return 'No se pudo conectar con el servidor. Comprueba que la API esté en ejecución e intenta nuevamente.';
    if (error.status === 401)
      return 'La sesión no es válida o ha vencido. Inicia sesión nuevamente.';
    if (error.status === 403)
      return 'Tu cuenta no tiene permiso para realizar esta operación.';
    if (error.status === 413)
      return 'La fotografía supera el tamaño permitido de 5 MB.';
    if (error.status === 404 && !error.error?.detail)
      return 'Esta función no está disponible por el momento. Comunícate con la administración.';
    if (error.status === 502 || error.status === 503)
      return (error.status === 503 && typeof error.error?.detail === 'string' && error.error.detail)
        || 'El servicio no está disponible temporalmente. Intenta nuevamente en unos momentos.';
    if (error.status >= 500)
      return 'El servidor no pudo completar la operación. Intenta nuevamente más tarde.';
    return (
      error.error?.detail ??
      (Object.values(error.error?.errors ?? {})
        .flat()
        .join(' ') ||
        'No se pudo completar la operación. Intenta nuevamente.')
    );
  }
  return 'No se pudo completar la operación. Intenta nuevamente.';
}
