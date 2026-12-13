import { HttpErrorResponse } from '@angular/common/http';
import { TimeoutError } from 'rxjs';
import { idioma, t } from '../i18n/idioma';
import { VARIABLES_SERVIDOR } from '../i18n/en-servidor';

// Mensaje para el huésped: los de negocio (detail) se muestran traducidos; los técnicos, nunca
export function apiError(error: unknown): string {
  const timeout = t('La solicitud tardó demasiado. Intenta nuevamente.');
  if (error instanceof TimeoutError) return timeout;
  if (error instanceof HttpErrorResponse) {
    const detalle = typeof error.error?.detail === 'string' && error.error.detail ? servidor(error.error.detail) : null;
    if (error.status === 408 || error.status === 504) return timeout;
    if (error.status === 0) return t('No se pudo conectar con el hotel. Revisa tu conexión e intenta nuevamente.');
    if (error.status === 401) return detalle ?? t('Tu sesión venció. Inicia sesión nuevamente.');
    if (error.status === 403) return detalle ?? t('Tu cuenta no puede realizar esta operación.');
    if (error.status === 413) return t('La fotografía supera el tamaño permitido de 5 MB.');
    if (error.status === 429) return t('Hiciste demasiados intentos seguidos. Espera un minuto e intenta de nuevo.');
    if (error.status === 404 && !detalle) return t('Esta función no está disponible por el momento.');
    if (error.status === 502 || error.status === 503)
      return detalle ?? t('El servicio no está disponible temporalmente. Intenta en unos momentos.');
    if (error.status >= 500) return t('El hotel no pudo completar la operación. Intenta más tarde.');
    return detalle ??
      (Object.values(error.error?.errors ?? {}).flat().map((m) => servidor(String(m))).join(' ') ||
        t('No se pudo completar la operación.'));
  }
  // Errores propios de la app (por ejemplo, una cuenta sin acceso de huésped)
  if (error instanceof Error && error.message) return t(error.message);
  return t('No se pudo completar la operación.');
}

// El servidor responde en español. El mismo código 50xxx se usa con mensajes distintos en la BD,
// así que se traduce por el texto exacto; los que llevan datos variables, con un patrón
export function servidor(detalle: string): string {
  if (idioma() === 'en') {
    for (const [patron, ingles] of VARIABLES_SERVIDOR) {
      const m = patron.exec(detalle);
      if (m) return ingles.replace(/\$(\d)/g, (_, i: string) => m[Number(i)] ?? '');
    }
  }
  return t(detalle);
}
