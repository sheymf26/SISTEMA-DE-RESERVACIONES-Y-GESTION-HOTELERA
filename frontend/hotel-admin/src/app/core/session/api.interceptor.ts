import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { Router } from '@angular/router';
import { catchError, from, switchMap, throwError } from 'rxjs';
import { ApiSessionService } from './api-session.service';

export const apiInterceptor: HttpInterceptorFn = (request, next) => {
  if (!request.url.startsWith('/api/') || request.url.startsWith('/api/auth/'))
    return next(request);
  const session = inject(ApiSessionService);
  const router = inject(Router);
  return from(session.accessToken()).pipe(
    switchMap((token) =>
      next(
        token
          ? request.clone({ setHeaders: { Authorization: `Bearer ${token}` } })
          : request,
      ),
    ),
    catchError((error: unknown) => {
      if (error instanceof HttpErrorResponse) {
        // Conservar el diagnóstico sin cuerpos, cabeceras, tokens ni parámetros.
        console.warn('No se completó una solicitud a la API.', {
          metodo: request.method,
          ruta: request.url.split(/[?#]/)[0],
          estado: error.status,
        });
      }
      if (error instanceof HttpErrorResponse && error.status === 401) {
        session.clear();
        void router.navigate(['/login']);
      }
      return throwError(() => error);
    }),
  );
};
