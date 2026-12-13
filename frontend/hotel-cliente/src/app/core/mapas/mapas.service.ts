import { DOCUMENT } from '@angular/common';
import { Injectable, inject } from '@angular/core';
import { CallbackID, Geolocation } from '@capacitor/geolocation';
import { Punto, Ruta, rutaDesdeOsrm } from './navegacion';

export interface UbicacionHotel extends Punto { nombre: string; direccion: string }

// Servidor público de OSRM (OpenStreetMap): rutas en carro sin clave, para uso académico moderado
const OSRM = 'https://router.project-osrm.org/route/v1/driving';

// "Cómo llegar": destino fijo (assets/ubicacion-hotel.json), ruta de OSRM y GPS de Capacitor
// (en el navegador usa el del navegador). El mapa es Leaflet con OpenStreetMap: sin clave ni cobro
@Injectable({ providedIn: 'root' })
export class MapasService {
  private readonly document = inject(DOCUMENT);
  private hotel: Promise<UbicacionHotel> | null = null;
  private seguimiento: CallbackID | null = null;

  ubicacionHotel(): Promise<UbicacionHotel> {
    this.hotel ??= this.leer<UbicacionHotel>('assets/ubicacion-hotel.json').then((u) => {
      if (!u || typeof u.lat !== 'number' || typeof u.lng !== 'number') throw new Error('La ubicación del hotel no está configurada.');
      return u;
    }).catch((e) => {
      this.hotel = null;
      throw e;
    });
    return this.hotel;
  }

  async ruta(desde: Punto, hasta: Punto): Promise<Ruta> {
    const url = `${OSRM}/${desde.lng},${desde.lat};${hasta.lng},${hasta.lat}?overview=full&geometries=geojson&steps=true`;
    const respuesta = await fetch(url, { credentials: 'omit' });
    if (!respuesta.ok) throw new Error('El servicio de rutas no respondió. Intenta de nuevo en un momento.');
    return rutaDesdeOsrm(await respuesta.json());
  }

  // En Android pide el permiso; en el navegador checkPermissions no existe y el propio navegador lo pregunta
  async permiso(): Promise<boolean> {
    try {
      const estado = await Geolocation.checkPermissions();
      if (estado.location === 'granted') return true;
      if (estado.location === 'denied') return false;
      return (await Geolocation.requestPermissions()).location === 'granted';
    } catch {
      return true;
    }
  }

  async posicionActual(): Promise<Punto> {
    if (!(await this.permiso())) throw new Error('Activa el permiso de ubicación para calcular la ruta.');
    const p = await Geolocation.getCurrentPosition({ enableHighAccuracy: true, timeout: 15000, maximumAge: 5000 });
    return { lat: p.coords.latitude, lng: p.coords.longitude };
  }

  async seguir(alMoverse: (p: Punto & { precision: number }) => void, alFallar: (mensaje: string) => void): Promise<void> {
    await this.detener();
    if (!(await this.permiso())) throw new Error('Activa el permiso de ubicación para navegar.');
    this.seguimiento = await Geolocation.watchPosition({ enableHighAccuracy: true, timeout: 15000, maximumAge: 2000 }, (p, error) => {
      if (error) alFallar('Se perdió la señal del GPS.');
      else if (p) alMoverse({ lat: p.coords.latitude, lng: p.coords.longitude, precision: p.coords.accuracy });
    });
  }

  // Al salir de la pantalla: el GPS no queda encendido
  async detener(): Promise<void> {
    if (this.seguimiento === null) return;
    const id = this.seguimiento;
    this.seguimiento = null;
    await Geolocation.clearWatch({ id });
  }

  enlaceWaze(p: Punto): string {
    return `https://waze.com/ul?ll=${p.lat},${p.lng}&navigate=yes`;
  }

  enlaceGoogleMaps(p: Punto): string {
    return `https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}&travelmode=driving`;
  }

  private async leer<T>(ruta: string): Promise<T> {
    const r = await fetch(new URL(ruta, this.document.baseURI), { cache: 'no-store', credentials: 'omit' });
    if (!r.ok) throw new Error('La ubicación del hotel no está configurada.');
    return (await r.json()) as T;
  }
}
