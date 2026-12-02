import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { throwError } from 'rxjs';
import { PublicConfigurationService } from './public-configuration.service';

// Los servicios conservan sus rutas /api; solo esta capa conoce el destino público.
export const apiEndpointInterceptor: HttpInterceptorFn = (request, next) => {
  if (!request.url.startsWith('/api/')) return next(request);
  const configuration = inject(PublicConfigurationService);
  try {
    return next(request.clone({
      url: configuration.resolve(request.url),
      withCredentials: true,
      setHeaders: { 'ngsw-bypass': 'true' },
    }));
  } catch (error) {
    return throwError(() => new HttpErrorResponse({
      status: 503,
      statusText: 'API sin configurar',
      error: { detail: error instanceof Error ? error.message : configuration.error },
    }));
  }
};
