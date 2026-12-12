import { Route, Routes } from '@angular/router';
import { HOTEL_MODULES } from './core/navigation/module-catalog';
import { moduleGuard, sessionGuard } from './core/session/session.guard';

type Loader = NonNullable<Route['loadComponent']>;

// Pantalla de cada módulo; los que no tienen backend muestran la página genérica
const PAGES: Record<string, Loader> = {
  notificaciones: () => import('./features/notifications/notifications.component').then(m => m.NotificationsComponent),
  dashboard: () =>
    import('./features/dashboard/dashboard.component').then((m) => m.DashboardComponent),
  'mi-perfil': () =>
    import('./features/profile/profile.component').then((m) => m.ProfileComponent),
  habitaciones: () =>
    import('./features/rooms/rooms.component').then((m) => m.RoomsComponent),
  reservaciones: () =>
    import('./features/reservations/reservations.component').then((m) => m.ReservationsComponent),
  recepcion: () =>
    import('./features/reception/reception.component').then((m) => m.ReceptionComponent),
  'check-in-check-out': () =>
    import('./features/reception/check-in-out.component').then((m) => m.CheckInOutComponent),
  clientes: () =>
    import('./features/clients/clients.component').then((m) => m.ClientsComponent),
  huespedes: () =>
    import('./features/guests/guests.component').then((m) => m.GuestsComponent),
  pagos: () =>
    import('./features/payments/payments.component').then((m) => m.PaymentsComponent),
  facturacion: () =>
    import('./features/billing/billing.component').then((m) => m.BillingComponent),
  cocina: () =>
    import('./features/kitchen/orders-board.component').then((m) => m.OrdersBoardComponent),
  'servicio-a-la-habitacion': () =>
    import('./features/kitchen/orders-board.component').then((m) => m.OrdersBoardComponent),
  restaurante: () =>
    import('./features/kitchen/menu.component').then((m) => m.MenuComponent),
  'edificios-y-pisos': () =>
    import('./features/facilities/buildings.component').then((m) => m.BuildingsComponent),
  limpieza: () =>
    import('./features/housekeeping/housekeeping.component').then((m) => m.HousekeepingComponent),
  mantenimiento: () =>
    import('./features/maintenance/maintenance.component').then((m) => m.MaintenanceComponent),
  parqueos: () =>
    import('./features/parking/parking.component').then((m) => m.ParkingComponent),
  cocteleria: () =>
    import('./features/bar/bar.component').then((m) => m.BarComponent),
  aprobaciones: () =>
    import('./features/approvals/approvals.component').then((m) => m.ApprovalsComponent),
  'configuracion-general': () =>
    import('./features/settings/settings.component').then((m) => m.SettingsComponent),
  cotizaciones: () =>
    import('./features/quotes/quotes.component').then((m) => m.QuotesComponent),
  empleados: () =>
    import('./features/payroll/employees.component').then((m) => m.EmployeesComponent),
  nomina: () =>
    import('./features/payroll/payroll.component').then((m) => m.PayrollComponent),
  reportes: () =>
    import('./features/reports/reports.component').then((m) => m.ReportsComponent),
  'usuarios-y-permisos': () =>
    import('./features/users/users.component').then((m) => m.UsersComponent),
};

const placeholder: Loader = () =>
  import('./features/module-page/module-page.component').then((m) => m.ModulePageComponent);

export const routes: Routes = [
  {
    path: 'login',
    title: 'Iniciar sesión · Gestión Hotelera',
    loadComponent: () =>
      import('./features/login/login.component').then(
        (module) => module.LoginComponent,
      ),
  },
  // Recuperación de contraseña: públicas, el enlace del correo apunta a /restablecer-password?token=
  {
    path: 'recuperar-password',
    title: 'Recuperar contraseña · Gestión Hotelera',
    loadComponent: () =>
      import('./features/login/password-recovery.component').then((m) => m.PasswordRecoveryComponent),
  },
  {
    path: 'restablecer-password',
    title: 'Restablecer contraseña · Gestión Hotelera',
    loadComponent: () =>
      import('./features/login/password-recovery.component').then((m) => m.PasswordRecoveryComponent),
  },
  {
    path: '',
    canActivate: [sessionGuard],
    canActivateChild: [moduleGuard],
    loadComponent: () =>
      import('./layout/shell/shell.component').then(
        (module) => module.ShellComponent,
      ),
    children: [
      { path: '', pathMatch: 'full', redirectTo: 'dashboard' },
      ...HOTEL_MODULES.map((module) => ({
        path: module.path,
        title: `${module.label} · Gestión Hotelera`,
        data: { label: module.label },
        loadComponent: PAGES[module.path] ?? placeholder,
      })),
    ],
  },
  { path: '**', redirectTo: 'dashboard' },
];
