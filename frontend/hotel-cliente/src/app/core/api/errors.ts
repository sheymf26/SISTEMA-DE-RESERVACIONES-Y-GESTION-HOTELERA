import { HttpErrorResponse } from '@angular/common/http';
import { TimeoutError } from 'rxjs';

// Mensaje para el huésped: los de negocio (detail) se muestran tal cual; los técnicos, nunca
export function apiError(error: unknown): string {
  const timeout = 'La solicitud tardó demasiado. Intenta nuevamente.';
  if (error instanceof TimeoutError) return timeout;
  if (error instanceof HttpErrorResponse) {
    if (error.status === 408 || error.status === 504) return timeout;
    if (error.status === 0) return 'No se pudo conectar con el hotel. Revisa tu conexión e intenta nuevamente.';
    if (error.status === 401) return error.error?.detail ?? 'Tu sesión venció. Inicia sesión nuevamente.';
    if (error.status === 403) return error.error?.detail ?? 'Tu cuenta no puede realizar esta operación.';
    if (error.status === 413) return 'La fotografía supera el tamaño permitido de 5 MB.';
    if (error.status === 429) return 'Hiciste demasiados intentos seguidos. Espera un minuto e intenta de nuevo.';
    if (error.status === 404 && !error.error?.detail) return 'Esta función no está disponible por el momento.';
    if (error.status === 502 || error.status === 503)
      return (typeof error.error?.detail === 'string' && error.error.detail) ||
        'El servicio no está disponible temporalmente. Intenta en unos momentos.';
    if (error.status >= 500) return 'El hotel no pudo completar la operación. Intenta más tarde.';
    return error.error?.detail ??
      (Object.values(error.error?.errors ?? {}).flat().join(' ') || 'No se pudo completar la operación.');
  }
  // Errores propios de la app (por ejemplo, una cuenta sin acceso de huésped)
  if (error instanceof Error && error.message) return error.message;
  return 'No se pudo completar la operación.';
}
