import { DOCUMENT } from '@angular/common';
import { Injectable, InjectionToken, inject, isDevMode } from '@angular/core';
import { Capacitor } from '@capacitor/core';

export const PUBLIC_CONFIG_ENVIRONMENT = new InjectionToken('PUBLIC_CONFIG_ENVIRONMENT', {
  providedIn: 'root',
  factory: () => ({ development: isDevMode(), native: Capacitor.isNativePlatform() }),
});

export function validateApiBaseUrl(value: unknown): string | null {
  if (value === null || value === '') return null;
  if (value === '/api') return value;
  if (typeof value !== 'string') throw new Error('La URL pública de la API no es válida.');
  const url = new URL(value);
  if (
    url.protocol !== 'https:' || url.username || url.password || url.search || url.hash ||
    /^(localhost|127(?:\.\d+){3}|\[::1\]|0\.0\.0\.0)$/i.test(url.hostname) ||
    !url.pathname.replace(/\/$/, '').endsWith('/api')
  ) {
    throw new Error('La API publicada debe usar HTTPS y una dirección pública terminada en /api.');
  }
  return url.href.replace(/\/$/, '');
}

@Injectable({ providedIn: 'root' })
export class PublicConfigurationService {
  private readonly environment = inject(PUBLIC_CONFIG_ENVIRONMENT);
  private readonly document = inject(DOCUMENT);
  private base: string | null = this.environment.development && !this.environment.native ? '/api' : null;
  error = 'La API pública todavía no está configurada. Completa assets/configuracion-publica.json antes de utilizar el sistema publicado.';

  async initialize(): Promise<void> {
    if (this.environment.development && !this.environment.native) return;
    try {
      const response = await fetch(new URL('assets/configuracion-publica.json', this.document.baseURI), {
        cache: 'no-store', credentials: 'omit',
      });
      if (!response.ok) throw new Error('No se pudo cargar la configuración pública.');
      const config: unknown = await response.json();
      if (!config || typeof config !== 'object' || Array.isArray(config) ||
          Object.keys(config).some((key) => key !== 'apiBaseUrl') || !('apiBaseUrl' in config)) {
        throw new Error('La configuración pública solo admite apiBaseUrl.');
      }
      this.base = validateApiBaseUrl(config.apiBaseUrl);
      if (this.environment.native && this.base === '/api') {
        this.base = null;
        throw new Error('Android necesita la URL HTTPS pública de la API; /api apunta al dispositivo.');
      }
    } catch (error) {
      this.base = null;
      this.error = error instanceof Error
        ? error.message
        : 'No se pudo cargar la configuración pública de la API.';
    }
  }

  resolve(path: string): string {
    if (!this.base) throw new Error(this.error);
    return this.base + path.slice('/api'.length);
  }
}
