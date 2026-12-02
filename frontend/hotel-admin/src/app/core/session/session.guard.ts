import { inject } from '@angular/core';
import { CanActivateChildFn, CanActivateFn, Router } from '@angular/router';
import { canAccessModule, HOTEL_MODULES } from '../navigation/module-catalog';
import { SESSION_GATEWAY } from './session-gateway';

// La API verifica permisos en cada petición; el guard conserva la navegación.
export const sessionGuard: CanActivateFn = async () => {
  const session = inject(SESSION_GATEWAY);
  const router = inject(Router);
  const authenticated =
    'restore' in session
      ? await (session as { restore(): Promise<boolean> }).restore()
      : !!session.user();
  return authenticated ? true : router.createUrlTree(['/login']);
};

export const moduleGuard: CanActivateChildFn = (route) => {
  const session = inject(SESSION_GATEWAY);
  const user = session.user();
  const router = inject(Router);

  if (!user) {
    return router.createUrlTree(['/login']);
  }
  if (session.mustChangePassword?.() && route.routeConfig?.path !== 'mi-perfil')
    return router.createUrlTree(['/mi-perfil']);

  const module = HOTEL_MODULES.find(
    (item) => item.path === route.routeConfig?.path,
  );
  return module && canAccessModule(module, user.roles, user.permissions)
    ? true
    : router.createUrlTree(['/dashboard']);
};
