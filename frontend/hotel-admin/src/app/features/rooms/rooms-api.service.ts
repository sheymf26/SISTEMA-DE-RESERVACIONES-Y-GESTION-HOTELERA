import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import {
  ApiRoomFilters,
  RoomCatalogs,
  RoomCreate,
  RoomDto,
  RoomEdit,
  RoomPage,
} from './models/room-api';

@Injectable({ providedIn: 'root' })
export class RoomsApiService {
  private readonly http = inject(HttpClient);
  private readonly url = '/api/habitaciones';

  list(filters: ApiRoomFilters, page: number) {
    let params = new HttpParams().set('pagina', page).set('tamano', 12);
    const values = {
      idEdificio: filters.building,
      piso: filters.floor,
      idTipoHabitacion: filters.type,
      estado: filters.status,
    };
    for (const [key, value] of Object.entries(values)) {
      if (value !== '') params = params.set(key, value);
    }
    return this.http.get<RoomPage>(`${this.url}/pagina`, { params });
  }
  catalogs() {
    return this.http.get<RoomCatalogs>(`${this.url}/catalogos`);
  }
  get(id: number) {
    return this.http.get<RoomDto>(`${this.url}/${id}/gestion`);
  }
  create(value: RoomCreate) {
    return this.http.post<RoomDto>(this.url, value);
  }
  edit(id: number, value: RoomEdit) {
    return this.http.put<RoomDto>(`${this.url}/${id}`, value);
  }
  upload(room: RoomDto, file: File, principal: boolean) {
    const body = new FormData();
    body.set('archivo', file);
    body.set('rowVersion', room.rowVersion);
    body.set('esPrincipal', String(principal));
    return this.http.post<RoomDto>(
      `${this.url}/${room.idHabitacion}/fotos`,
      body,
    );
  }
  photo(room: RoomDto, photo: number, remove: boolean) {
    const url = `${this.url}/${room.idHabitacion}/fotos/${photo}`;
    const body = { rowVersion: room.rowVersion };
    return remove
      ? this.http.delete<RoomDto>(url, { body })
      : this.http.put<RoomDto>(`${url}/principal`, body);
  }
}
