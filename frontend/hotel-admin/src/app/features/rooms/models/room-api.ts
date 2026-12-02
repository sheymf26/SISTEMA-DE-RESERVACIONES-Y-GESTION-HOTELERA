import { RoomStatus } from './room';

export interface Amenity {
  idAmenidad: number;
  nombre: string;
}
export interface RoomPhoto {
  idFoto: number;
  url: string;
  esPrincipal: boolean;
  ordenVisualizacion: number;
}
export interface RoomTypeDto {
  idTipoHabitacion: number;
  nombre: string;
  capacidadBase: number;
  capacidadMaxima: number;
  cantidadCamas: number | null;
  tipoCama: string | null;
  precioNoche: number;
  metrosCuadrados: number | null;
  descripcion: string | null;
  activo: boolean;
  amenidades: Amenity[];
}
export interface RoomDto {
  idHabitacion: number;
  codigo: string;
  idEdificio: number;
  edificio: string;
  idPiso: number;
  piso: number;
  numeroEnPiso: number;
  tipo: RoomTypeDto;
  estado: RoomStatus;
  activa: boolean;
  rowVersion: string;
  amenidadesEspecificas: Amenity[];
  fotos: RoomPhoto[];
}
export interface RoomCatalogs {
  edificios: { idEdificio: number; codigo: string; nombre: string }[];
  pisos: { idPiso: number; idEdificio: number; numero: number }[];
  tipos: RoomTypeDto[];
  amenidades: Amenity[];
  ubicacionesDisponibles: { idPiso: number; numeroEnPiso: number }[];
  estados: RoomStatus[];
}
export interface RoomPage {
  elementos: RoomDto[];
  total: number;
  pagina: number;
  tamano: number;
}
export interface RoomWrite {
  idTipoHabitacion: number;
  estado: RoomStatus;
  amenidades: number[];
}
export interface RoomCreate extends RoomWrite {
  idEdificio: number;
  idPiso: number;
  numeroEnPiso: number;
}
export interface RoomEdit extends RoomWrite {
  activa: boolean;
  rowVersion: string;
}
export interface ApiRoomFilters {
  building: number | '';
  floor: number | '';
  type: number | '';
  status: RoomStatus | '';
}
export const EMPTY_API_FILTERS: ApiRoomFilters = {
  building: '',
  floor: '',
  type: '',
  status: '',
};
