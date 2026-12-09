import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';
import { Page } from '../../shared/page';

export interface BarPanel {
  pendientes: number;
  enPreparacion: number;
  listos: number;
  entregadosHoy: number;
}
// Una línea por bebida: el bartender la prepara y la marca lista
export interface BarLine {
  idPedidoDetalle: number;
  idPedido: number;
  destino: string;
  ubicacion: string | null;
  habitacion: string;
  idProducto: number;
  producto: string;
  cantidad: number;
  estadoLinea: string;
  estadoPedido: string;
  soloBar: boolean;
  notas: string | null;
  fechaPedido: string;
  fechaInicio: string | null;
  fechaListo: string | null;
  bartender: string | null;
}
export interface BarProduct {
  idProducto: number;
  nombre: string;
  descripcion: string | null;
  precio: number;
  stock: number | null;
  disponible: boolean;
  categoria: string;
}
export interface ActiveStay {
  idReservaHabitacion: number;
  idReserva: number;
  codigoReserva: string;
  habitacion: string;
  huesped: string;
  fechaSalida: string;
}
export interface CategoryArea {
  idCategoria: number;
  nombre: string;
  area: string;
  activa: boolean;
  productos: number;
}
export interface BarOrderRequest {
  idReservaHabitacion: number;
  items: { idProducto: number; cantidad: number }[];
  destino: string;
  ubicacion: string | null;
  notas: string | null;
}

export const DESTINATIONS = [
  { value: 'RESTAURANTE', label: 'Mesa del restaurante' },
  { value: 'HABITACION', label: 'Habitación' },
  { value: 'PISCINA', label: 'Piscina' },
];

@Injectable({ providedIn: 'root' })
export class BarApiService {
  private readonly http = inject(HttpClient);

  panel() {
    return this.http.get<BarPanel>('/api/cocteleria/panel');
  }
  // Sin estado: lo que está en curso. Con fecha: lo de ese día
  lines(estado: string | null = null, fecha: string | null = null) {
    return this.http.get<Page<BarLine>>('/api/cocteleria/lineas', {
      params: queryParams({ estado, fecha, tamano: 100 }),
    });
  }
  create(request: BarOrderRequest) {
    return this.http.post<unknown>('/api/cocteleria/pedidos', request);
  }
  start(idDetalle: number) {
    return this.http.post<void>(`/api/cocteleria/lineas/${idDetalle}/inicio`, {});
  }
  ready(idDetalle: number) {
    return this.http.post<void>(`/api/cocteleria/lineas/${idDetalle}/listo`, {});
  }
  products(soloDisponibles = false) {
    return this.http.get<BarProduct[]>('/api/cocteleria/productos', {
      params: queryParams({ soloDisponibles: soloDisponibles || null }),
    });
  }
  soldOut(idProducto: number) {
    return this.http.post<void>(`/api/cocteleria/productos/${idProducto}/agotado`, {});
  }
  stays(texto: string) {
    return this.http.get<ActiveStay[]>('/api/cocteleria/estadias', { params: queryParams({ texto }) });
  }
  // Restaurante: qué categorías prepara el bar
  categoryAreas() {
    return this.http.get<CategoryArea[]>('/api/categorias-menu/areas');
  }
  setCategoryArea(idCategoria: number, area: string) {
    return this.http.patch<void>(`/api/categorias-menu/${idCategoria}/area`, { area });
  }
}
