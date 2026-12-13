import { Routes } from '@angular/router';
import { authGuard, guestGuard } from './core/session/guards';

// Pestañas: Inicio y Cuenta se ven sin sesión; Reservas y Pedidos piden login.
// Los detalles se abren fuera de las pestañas, con botón de regreso
export const routes: Routes = [
  // Cuenta
  { path: 'login', canActivate: [guestGuard], loadComponent: () => import('./pages/auth/login.page').then((m) => m.LoginPage) },
  { path: 'registro', canActivate: [guestGuard], loadComponent: () => import('./pages/auth/registro.page').then((m) => m.RegistroPage) },
  { path: 'recuperar', loadComponent: () => import('./pages/auth/recuperar.page').then((m) => m.RecuperarPage) },
  { path: 'restablecer-password', loadComponent: () => import('./pages/auth/restablecer.page').then((m) => m.RestablecerPage) },
  { path: 'perfil', canActivate: [authGuard], loadComponent: () => import('./pages/cuenta/perfil.page').then((m) => m.PerfilPage) },
  { path: 'datos-fiscales', canActivate: [authGuard], loadComponent: () => import('./pages/cuenta/datos-fiscales.page').then((m) => m.DatosFiscalesPage) },
  { path: 'facturas', canActivate: [authGuard], loadComponent: () => import('./pages/facturas/facturas.page').then((m) => m.FacturasPage) },
  { path: 'factura/:id', canActivate: [authGuard], loadComponent: () => import('./pages/facturas/factura-detalle.page').then((m) => m.FacturaDetallePage) },

  // Reservar
  { path: 'como-llegar', loadComponent: () => import('./pages/como-llegar/como-llegar.page').then((m) => m.ComoLlegarPage) },
  { path: 'disponibilidad', loadComponent: () => import('./pages/reservar/disponibilidad.page').then((m) => m.DisponibilidadPage) },
  { path: 'reservar', canActivate: [authGuard], loadComponent: () => import('./pages/reservar/reservar.page').then((m) => m.ReservarPage) },
  { path: 'reserva/:id', canActivate: [authGuard], loadComponent: () => import('./pages/reservas/reserva-detalle.page').then((m) => m.ReservaDetallePage) },
  { path: 'reserva/:id/pagar', canActivate: [authGuard], loadComponent: () => import('./pages/reservas/pagar.page').then((m) => m.PagarPage) },
  { path: 'reserva/:id/llave', canActivate: [authGuard], loadComponent: () => import('./pages/reservas/llave.page').then((m) => m.LlavePage) },

  // Servicio a la habitación
  { path: 'pedido/:id', canActivate: [authGuard], loadComponent: () => import('./pages/pedidos/pedido-detalle.page').then((m) => m.PedidoDetallePage) },

  {
    path: '',
    loadComponent: () => import('./pages/tabs/tabs.page').then((m) => m.TabsPage),
    children: [
      { path: 'inicio', loadComponent: () => import('./pages/inicio/inicio.page').then((m) => m.InicioPage) },
      { path: 'reservas', canActivate: [authGuard], loadComponent: () => import('./pages/reservas/reservas.page').then((m) => m.ReservasPage) },
      { path: 'pedidos', canActivate: [authGuard], loadComponent: () => import('./pages/pedidos/pedidos.page').then((m) => m.PedidosPage) },
      { path: 'cuenta', loadComponent: () => import('./pages/cuenta/cuenta.page').then((m) => m.CuentaPage) },
      { path: '', pathMatch: 'full', redirectTo: 'inicio' },
    ],
  },
  { path: '**', redirectTo: 'inicio' },
];
