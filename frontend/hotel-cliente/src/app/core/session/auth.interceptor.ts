import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { Router } from '@angular/router';
import { catchError, from, switchMap, throwError } from 'rxjs';
import { SessionService } from './session.service';

// Rutas que no llevan token (las maneja la propia sesión o son públicas de autenticación)
const SIN_TOKEN = ['/api/auth/login', '/api/auth/refrescar', '/api/auth/registro',
  '/api/auth/recuperar-password', '/api/auth/restablecer-password'];

export const authInterceptor: HttpInterceptorFn = (request, next) => {
  if (!request.url.startsWith('/api/') || SIN_TOKEN.includes(request.url) || request.headers.has('Authorization'))
    return next(request);
  const session = inject(SessionService);
  const router = inject(Router);
  return from(session.accessToken()).pipe(
    switchMap((token) => next(token ? request.clone({ setHeaders: { Authorization: `Bearer ${token}` } }) : request)),
    catchError((error: unknown) => {
      // Con sesión vencida o revocada se vuelve al login conservando a dónde iba
      if (error instanceof HttpErrorResponse && error.status === 401 && session.autenticado()) {
        session.limpiar();
        void router.navigate(['/login'], { queryParams: { volver: router.url } });
      }
      return throwError(() => error);
    }),
  );
};
