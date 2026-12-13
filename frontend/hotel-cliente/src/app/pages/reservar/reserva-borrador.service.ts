import { Injectable, computed, signal } from '@angular/core';
import { DisponibilidadTipo } from '../../core/api/models';

export interface LineaBorrador {
  idTipoHabitacion: number;
  tipo: string;
  capacidadMaxima: number;
  adultos: number;
  ninos: number;
}

export interface BusquedaReserva {
  entrada: string;
  salida: string;
  personas: number;
}

// Reserva en construcción entre "Disponibilidad" y "Reservar". Se guarda en sessionStorage para
// sobrevivir al login (si el huésped busca sin sesión, inicia sesión y vuelve aquí)
const CLAVE = 'hc_borrador_reserva';

@Injectable({ providedIn: 'root' })
export class ReservaBorradorService {
  readonly busqueda = signal<BusquedaReserva | null>(null);
  readonly tipos = signal<DisponibilidadTipo[]>([]);
  readonly lineas = signal<LineaBorrador[]>([]);
  readonly personas = computed(() => this.lineas().reduce((s, l) => s + l.adultos + l.ninos, 0));

  constructor() {
    try {
      const guardado = JSON.parse(sessionStorage.getItem(CLAVE) ?? 'null') as
        { busqueda: BusquedaReserva; tipos: DisponibilidadTipo[]; lineas: LineaBorrador[] } | null;
      if (guardado) {
        this.busqueda.set(guardado.busqueda);
        this.tipos.set(guardado.tipos);
        this.lineas.set(guardado.lineas);
      }
    } catch {
      sessionStorage.removeItem(CLAVE);
    }
  }

  iniciar(busqueda: BusquedaReserva, tipos: DisponibilidadTipo[], tipo: DisponibilidadTipo): void {
    this.busqueda.set(busqueda);
    this.tipos.set(tipos);
    this.lineas.set([this.nuevaLinea(tipo, busqueda.personas)]);
    this.guardar();
  }

  agregar(tipo: DisponibilidadTipo): void {
    this.lineas.update((l) => [...l, this.nuevaLinea(tipo, 1)]);
    this.guardar();
  }

  quitar(indice: number): void {
    this.lineas.update((l) => l.filter((_, i) => i !== indice));
    this.guardar();
  }

  // Cada habitación: al menos un adulto y no más de su capacidad máxima
  cambiar(indice: number, campo: 'adultos' | 'ninos', delta: number): void {
    this.lineas.update((l) => l.map((x, i) => {
      if (i !== indice) return x;
      const valor = x[campo] + delta;
      const otro = campo === 'adultos' ? x.ninos : x.adultos;
      if (valor < (campo === 'adultos' ? 1 : 0) || valor + otro > x.capacidadMaxima) return x;
      return { ...x, [campo]: valor };
    }));
    this.guardar();
  }

  // Cuántas habitaciones de un tipo ya están en el borrador (no se pueden pedir más que las disponibles)
  usadas(idTipo: number): number {
    return this.lineas().filter((l) => l.idTipoHabitacion === idTipo).length;
  }

  limpiar(): void {
    this.busqueda.set(null);
    this.tipos.set([]);
    this.lineas.set([]);
    sessionStorage.removeItem(CLAVE);
  }

  private nuevaLinea(tipo: DisponibilidadTipo, personas: number): LineaBorrador {
    const adultos = Math.max(1, Math.min(personas, tipo.capacidadMaxima));
    return { idTipoHabitacion: tipo.idTipoHabitacion, tipo: tipo.tipo, capacidadMaxima: tipo.capacidadMaxima, adultos, ninos: 0 };
  }

  private guardar(): void {
    sessionStorage.setItem(CLAVE, JSON.stringify({ busqueda: this.busqueda(), tipos: this.tipos(), lineas: this.lineas() }));
  }
}
