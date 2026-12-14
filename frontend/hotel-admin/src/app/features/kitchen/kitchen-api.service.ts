import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { queryParams } from '../../shared/format';

export type OrderStatus =
  | 'PENDIENTE'
  | 'CONFIRMADO'
  | 'EN_PREPARACION'
  | 'EMPAQUETADO'
  | 'EN_CAMINO'
  | 'ENTREGADO'
  | 'CANCELADO';

export interface MenuCategory {
  idCategoria: number;
  nombre: string;
  activa: boolean;
  productos: number;
}
export interface MenuProduct {
  idProducto: number;
  idCategoria: number;
  categoria: string;
  nombre: string;
  descripcion: string | null;
  precio: number;
  minutosPreparacion: number;
  stock: number | null;
  codigoCabys: string | null;
  disponible: boolean;
}
// motivoCambio: lo ve el Jefe General si el precio cambia más del 15 %
export type ProductData = Omit<MenuProduct, 'idProducto' | 'categoria'> & { motivoCambio?: string | null };

export interface OrderTracking {
  idPedido: number;
  idReservaHabitacion: number;
  habitacion: string;
  estado: OrderStatus;
  etapa: number;
  fechaPedido: string;
  subtotal: number;
  cargoServicio: number;
  impuesto: number;
  total: number;
  minutosRestantes: number | null;
  horaEstimadaEntrega: string | null;
  progreso: number | null;
  puedeCancelarse: boolean;
}
export interface Order {
  seguimiento: OrderTracking;
  idReserva: number;
  codigoReserva: string;
  cliente: string;
  notas: string | null;
  motivoCancelacion: string | null;
  facturado: boolean;
  lineas: { idProducto: number; producto: string; cantidad: number; precioUnitario: number; subtotal: number }[];
  historial: { estadoAnterior: string | null; estadoNuevo: string; fecha: string }[];
}
export interface OrderPage {
  total: number;
  pagina: number;
  tamano: number;
  items: OrderTracking[];
}
export interface OrderRequest {
  idReservaHabitacion: number;
  items: { idProducto: number; cantidad: number }[];
  notas: string | null;
  destino?: 'HABITACION' | 'RESTAURANTE' | 'PISCINA';
  ubicacion?: string | null;
}
// Menú público (productos disponibles) y estadías activas: lo que necesita el mesero para tomar un pedido
export interface PublicMenuCategory {
  idCategoria: number;
  nombre: string;
  productos: { idProducto: number; nombre: string; descripcion: string | null; precio: number; minutosPreparacion: number }[];
}
export interface ActiveStayOption {
  idReservaHabitacion: number;
  habitacion: string;
  huesped: string;
}

// Tablero de cocina (/api/cocina) o de meseros (/api/servicio-habitacion)
export type Board = 'cocina' | 'servicio';
const BOARD_URL: Record<Board, string> = {
  cocina: '/api/cocina/pedidos',
  servicio: '/api/servicio-habitacion/pedidos',
};

@Injectable({ providedIn: 'root' })
export class KitchenApiService {
  private readonly http = inject(HttpClient);

  categories(includeInactive = true) {
    return this.http.get<MenuCategory[]>('/api/categorias-menu', {
      params: queryParams({ incluirInactivas: includeInactive }),
    });
  }
  createCategory(nombre: string, activa: boolean) {
    return this.http.post<{ idCategoria: number }>('/api/categorias-menu', { nombre, activa });
  }
  updateCategory(id: number, nombre: string, activa: boolean) {
    return this.http.put<void>(`/api/categorias-menu/${id}`, { nombre, activa });
  }
  products(idCategoria: number | null) {
    return this.http.get<MenuProduct[]>('/api/productos-menu', {
      params: queryParams({ idCategoria, incluirNoDisponibles: true }),
    });
  }
  createProduct(value: ProductData) {
    return this.http.post<MenuProduct>('/api/productos-menu', value);
  }
  updateProduct(id: number, value: ProductData) {
    return this.http.put<MenuProduct>(`/api/productos-menu/${id}`, value);
  }
  setAvailable(id: number, disponible: boolean) {
    return this.http.patch<void>(`/api/productos-menu/${id}/disponibilidad`, { disponible });
  }

  orders(board: Board, estado: string, fecha: string | null = null, pagina = 1) {
    return this.http.get<OrderPage>(BOARD_URL[board], {
      params: queryParams({ estado, fecha, pagina, tamano: 100 }),
    });
  }
  order(board: Board, id: number) {
    return this.http.get<Order>(`${BOARD_URL[board]}/${id}`);
  }
  setStatus(board: Board, id: number, estado: OrderStatus) {
    return this.http.put<Order>(`${BOARD_URL[board]}/${id}/estado`, { estado });
  }
  cancel(id: number, motivo: string) {
    return this.http.post<Order>(`${BOARD_URL.cocina}/${id}/cancelacion`, { motivo });
  }
  // Cocina: pedido por teléfono; servicio: el mesero toma el pedido en mesa, piscina o habitación
  create(request: OrderRequest, board: Board = 'cocina') {
    return this.http.post<Order>(BOARD_URL[board], request);
  }
  publicMenu() {
    return this.http.get<PublicMenuCategory[]>('/api/menu');
  }
  activeStays() {
    return this.http.get<ActiveStayOption[]>('/api/cocteleria/estadias');
  }
}
