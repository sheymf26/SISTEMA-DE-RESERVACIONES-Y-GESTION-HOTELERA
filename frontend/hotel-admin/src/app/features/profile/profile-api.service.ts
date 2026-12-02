import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';

export interface PersonalData {
  nombre: string;
  apellidos: string;
  correo: string;
  telefono: string | null;
}
export interface UserProfile extends PersonalData {
  idUsuario: number;
  nombreUsuario: string;
  activo: boolean;
  debeCambiarPassword: boolean;
  fotoUrl: string | null;
  roles: { codigo: string; nombre: string; nivelAutoridad: number }[];
}

@Injectable({ providedIn: 'root' })
export class ProfileApiService {
  private readonly http = inject(HttpClient);
  get() {
    return this.http.get<UserProfile>('/api/perfil');
  }
  edit(data: PersonalData) {
    return this.http.put<UserProfile>('/api/perfil', data);
  }
  username(nombreUsuario: string) {
    return this.http.put<UserProfile>('/api/perfil/usuario', { nombreUsuario });
  }
  photo(file: File) {
    const body = new FormData();
    body.set('archivo', file);
    return this.http.post<UserProfile>('/api/perfil/foto', body);
  }
}
