import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';

export interface UserSummary {
  idUsuario: number;
  nombreUsuario: string;
  nombreCompleto: string;
  correo: string;
  activo: boolean;
  debeCambiarPassword: boolean;
  bloqueadoHasta: string | null;
  ultimoAcceso: string | null;
  roles: string[];
}
export interface ModulePermissionRow {
  modulo: string;
  nombre: string;
  puedeVer: boolean;
  puedeCrear: boolean;
  puedeEditar: boolean;
  puedeAnular: boolean;
}
export interface Role {
  codigo: string;
  nombre: string;
  ambito: string;
  activo: boolean;
  permisos: ModulePermissionRow[];
}
export interface NewUser {
  idPersona: number;
  nombreUsuario: string;
  passwordTemporal: string;
  codigoRol: string;
}

@Injectable({ providedIn: 'root' })
export class UsersApiService {
  private readonly http = inject(HttpClient);

  users() {
    return this.http.get<UserSummary[]>('/api/usuarios');
  }
  roles() {
    return this.http.get<Role[]>('/api/roles');
  }
  create(value: NewUser) {
    return this.http.post<{ idUsuario: number }>('/api/usuarios', value);
  }
  addRole(id: number, role: string) {
    return this.http.put<void>(`/api/usuarios/${id}/roles/${encodeURIComponent(role)}`, {});
  }
  removeRole(id: number, role: string) {
    return this.http.delete<void>(`/api/usuarios/${id}/roles/${encodeURIComponent(role)}`);
  }
  setActive(id: number, activo: boolean) {
    return this.http.patch<void>(`/api/usuarios/${id}/estado`, { activo });
  }
}
