import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { SessionService } from './session.service';

// Pantallas del huésped: sin sesión se pide login y luego se regresa a la misma pantalla
export const authGuard: CanActivateFn = async (_route, state) => {
  const session = inject(SessionService);
  const router = inject(Router);
  return (await session.restaurar()) ? true : router.createUrlTree(['/login'], { queryParams: { volver: state.url } });
};

// Login y registro: si ya hay sesión se va al inicio
export const guestGuard: CanActivateFn = async () => {
  const session = inject(SessionService);
  const router = inject(Router);
  return (await session.restaurar()) ? router.createUrlTree(['/inicio']) : true;
};
