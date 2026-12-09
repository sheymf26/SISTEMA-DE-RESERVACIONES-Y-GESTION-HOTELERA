import { Role } from '../models/user';

export interface HotelModule {
  readonly path: string;
  readonly label: string;
  readonly icon: string;
  readonly roles: readonly Role[];
}

export interface NavigationGroup {
  readonly label: string;
  readonly modules: readonly HotelModule[];
}

const management: readonly Role[] = ['JEFE', 'jefe', 'administrador'];
const everyone: readonly Role[] = [...management, 'cocinero'];

// Catálogo compartido por rutas y menú; admite usuarios con varios roles.
export const NAVIGATION_GROUPS: readonly NavigationGroup[] = [
  {
    label: 'General',
    modules: [
      { path: 'dashboard', label: 'Dashboard', icon: 'home', roles: everyone },
      { path: 'mi-perfil', label: 'Mi perfil', icon: 'user', roles: everyone },
      {
        path: 'notificaciones',
        label: 'Notificaciones',
        icon: 'bell',
        roles: everyone,
      },
    ],
  },
  {
    label: 'Administración hotelera',
    modules: [
      {
        path: 'habitaciones',
        label: 'Habitaciones',
        icon: 'bed',
        roles: management,
      },
      {
        path: 'edificios-y-pisos',
        label: 'Edificios y pisos',
        icon: 'building',
        roles: management,
      },
      {
        path: 'reservaciones',
        label: 'Reservaciones',
        icon: 'calendar',
        roles: management,
      },
      {
        path: 'recepcion',
        label: 'Recepción',
        icon: 'desk',
        roles: management,
      },
      {
        path: 'check-in-check-out',
        label: 'Check-in y Check-out',
        icon: 'arrows',
        roles: management,
      },
      {
        path: 'cotizaciones',
        label: 'Cotizaciones',
        icon: 'file',
        roles: management,
      },
      { path: 'clientes', label: 'Clientes', icon: 'users', roles: management },
      {
        path: 'huespedes',
        label: 'Huéspedes',
        icon: 'user',
        roles: management,
      },
    ],
  },
  {
    label: 'Restaurante y servicios',
    modules: [
      {
        path: 'restaurante',
        label: 'Restaurante',
        icon: 'utensils',
        roles: everyone,
      },
      { path: 'cocina', label: 'Cocina', icon: 'chef', roles: everyone },
      {
        path: 'cocteleria',
        label: 'Coctelería',
        icon: 'glass',
        roles: management,
      },
      {
        path: 'servicio-a-la-habitacion',
        label: 'Servicio a la habitación',
        icon: 'tray',
        roles: everyone,
      },
      { path: 'parqueos', label: 'Parqueos', icon: 'car', roles: management },
      {
        path: 'limpieza',
        label: 'Limpieza',
        icon: 'sparkles',
        roles: management,
      },
      {
        path: 'mantenimiento',
        label: 'Mantenimiento',
        icon: 'tool',
        roles: management,
      },
    ],
  },
  {
    label: 'Administración financiera',
    modules: [
      { path: 'pagos', label: 'Pagos', icon: 'wallet', roles: management },
      {
        path: 'facturacion',
        label: 'Facturación',
        icon: 'receipt',
        roles: management,
      },
      { path: 'nomina', label: 'Nómina', icon: 'wallet', roles: management },
      { path: 'reportes', label: 'Reportes', icon: 'chart', roles: management },
    ],
  },
  {
    label: 'Gestión administrativa',
    modules: [
      {
        path: 'empleados',
        label: 'Empleados',
        icon: 'users',
        roles: management,
      },
      {
        path: 'usuarios-y-permisos',
        label: 'Usuarios y permisos',
        icon: 'shield',
        roles: management,
      },
      {
        path: 'aprobaciones',
        label: 'Aprobaciones',
        icon: 'check',
        roles: management,
      },
      {
        path: 'configuracion-general',
        label: 'Configuración general',
        icon: 'settings',
        roles: management,
      },
    ],
  },
];

export const HOTEL_MODULES = NAVIGATION_GROUPS.flatMap(
  (group) => group.modules,
);

// Permiso (seg.Modulo) que habilita cada pantalla; un empleado con varios roles ve la suma
export const MODULE_PERMISSION: Readonly<Record<string, string>> = {
  habitaciones: 'HABITACIONES',
  'edificios-y-pisos': 'HABITACIONES',
  limpieza: 'LIMPIEZA',
  mantenimiento: 'MANTENIMIENTO',
  reservaciones: 'RESERVAS',
  cotizaciones: 'COTIZACIONES',
  clientes: 'RESERVAS',
  huespedes: 'RESERVAS',
  recepcion: 'RECEPCION',
  'check-in-check-out': 'RECEPCION',
  restaurante: 'COCINA',
  cocina: 'COCINA',
  cocteleria: 'COCTELERIA',
  'servicio-a-la-habitacion': 'SERVICIO_HABITACION',
  parqueos: 'PARQUEO',
  pagos: 'FACTURACION',
  facturacion: 'FACTURACION',
  nomina: 'PLANILLA',
  reportes: 'REPORTES',
  empleados: 'PLANILLA',
  'usuarios-y-permisos': 'SEGURIDAD',
  aprobaciones: 'APROBACIONES',
  'configuracion-general': 'CONFIGURACION',
};

// Módulos cuyos cambios pueden quedar pendientes del Jefe General: quien los edita ve "Mis solicitudes"
const APPROVAL_SOURCES = ['HABITACIONES', 'COCINA', 'PLANILLA', 'CONFIGURACION', 'RESERVAS', 'FACTURACION'];

type Permission = { modulo: string; puedeVer: boolean; puedeEditar?: boolean; puedeAnular?: boolean };

export function canAccessModule(
  module: HotelModule,
  roles: readonly Role[],
  permissions?: readonly Permission[],
): boolean {
  if (permissions) {
    if (['dashboard', 'mi-perfil', 'notificaciones'].includes(module.path))
      return true;
    const code = MODULE_PERMISSION[module.path];
    if (permissions.some((p) => p.modulo === code && p.puedeVer)) return true;
    return (
      module.path === 'aprobaciones' &&
      permissions.some((p) => APPROVAL_SOURCES.includes(p.modulo) && (p.puedeEditar || p.puedeAnular))
    );
  }
  return roles.some((role) => module.roles.includes(role));
}
