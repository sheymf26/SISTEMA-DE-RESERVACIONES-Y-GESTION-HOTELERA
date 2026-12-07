import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { defer, finalize, throwError } from 'rxjs';
import { PublicConfigurationService } from './public-configuration.service';
import { ApiActivityService } from '../pwa/api-activity.service';

// Los servicios conservan sus rutas /api; solo esta capa conoce el destino público.
export const apiEndpointInterceptor: HttpInterceptorFn = (request, next) => {
  if (!request.url.startsWith('/api/')) return next(request);
  const configuration = inject(PublicConfigurationService);
  const activity = inject(ApiActivityService);
  try {
    const resolved = request.clone({
      url: configuration.resolve(request.url),
      withCredentials: true,
      setHeaders: { 'ngsw-bypass': 'true' },
    });
    if (['GET', 'HEAD', 'OPTIONS'].includes(request.method.toUpperCase())) return next(resolved);
    return defer(() => {
      activity.beginWrite();
      return next(resolved);
    }).pipe(finalize(() => activity.endWrite()));
  } catch (error) {
    return throwError(() => new HttpErrorResponse({
      status: 503,
      statusText: 'API sin configurar',
      error: { detail: error instanceof Error ? error.message : configuration.error },
    }));
  }
};
