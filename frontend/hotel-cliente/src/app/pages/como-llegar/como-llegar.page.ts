import { ChangeDetectionStrategy, Component, ElementRef, computed, inject, signal, viewChild } from '@angular/core';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonFooter, IonHeader, IonIcon, IonSpinner, IonTitle, IonToolbar,
  ViewDidEnter, ViewWillLeave,
} from '@ionic/angular';
import * as L from 'leaflet';
import { MapasService, UbicacionHotel } from '../../core/mapas/mapas.service';
import { Avance, Punto, Ruta, avance, distancia, textoDistancia, textoDuracion } from '../../core/mapas/navegacion';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

// Fuera de la ruta por más de esto se pide otra; como mucho una vez cada 20 s (el servidor de OSRM es público)
const DESVIO_MAXIMO = 60;
const ESPERA_RECALCULO = 20_000;
const LLEGADA = 50;
const VERDE = '#1f6f50';

// Íconos dibujados con CSS: Leaflet no necesita las imágenes de sus marcadores
const ICONO_HOTEL = L.divIcon({ className: 'pin-hotel', html: 'H', iconSize: [32, 32], iconAnchor: [16, 16] });
const ICONO_YO = L.divIcon({ className: 'pin-yo', iconSize: [20, 20], iconAnchor: [10, 10] });

// Navegación dentro de la app hasta el hotel (con la app abierta). Para segundo plano están Waze y Google Maps
@Component({
  selector: 'app-como-llegar',
  imports: [TPipe, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonFooter, IonButton, IonIcon, IonSpinner],
  templateUrl: './como-llegar.page.html',
  styleUrl: './como-llegar.page.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ComoLlegarPage implements ViewDidEnter, ViewWillLeave {
  private readonly mapas = inject(MapasService);
  private readonly contenedor = viewChild<ElementRef<HTMLDivElement>>('mapa');
  readonly textoDistancia = textoDistancia;
  readonly textoDuracion = textoDuracion;

  readonly hotel = signal<UbicacionHotel | null>(null);
  readonly ruta = signal<Ruta | null>(null);
  readonly progreso = signal<Avance | null>(null);
  readonly cargando = signal(true);
  readonly navegando = signal(false);
  readonly recalculando = signal(false);
  readonly llegaste = signal(false);
  readonly error = signal('');
  readonly aviso = signal('');

  // Tiempo restante proporcional a lo que falta de la ruta
  readonly segundosRestantes = computed(() => {
    const r = this.ruta(), a = this.progreso();
    if (!r) return 0;
    return a && r.distancia > 0 ? (r.duracion * a.restante) / r.distancia : r.duracion;
  });

  private mapa: L.Map | null = null;
  private linea: L.Polyline | null = null;
  private yo: L.Marker | null = null;
  private ultimoRecalculo = 0;

  async ionViewDidEnter(): Promise<void> {
    if (this.hotel()) return;
    this.cargando.set(true);
    this.error.set('');
    try {
      const hotel = await this.mapas.ubicacionHotel();
      this.hotel.set(hotel);
      this.crearMapa(hotel);
      await this.calcular();
    } catch (e) {
      this.error.set(e instanceof Error ? t(e.message) : t('No se pudo preparar la ruta.'));
    } finally {
      this.cargando.set(false);
    }
  }

  ionViewWillLeave(): void {
    void this.detener();
  }

  // Ruta desde la posición actual; también la usa el recálculo
  async calcular(desde?: Punto): Promise<void> {
    const hotel = this.hotel();
    if (!hotel) return;
    this.error.set('');
    try {
      const origen = desde ?? (await this.mapas.posicionActual());
      const ruta = await this.mapas.ruta(origen, hotel);
      this.ruta.set(ruta);
      this.progreso.set(avance(ruta, origen));
      this.dibujar(ruta, origen, !this.navegando());
    } catch (e) {
      this.error.set(e instanceof Error ? t(e.message) : t('No se pudo calcular la ruta.'));
    }
  }

  async iniciar(): Promise<void> {
    this.llegaste.set(false);
    this.aviso.set('');
    try {
      await this.mapas.seguir((p) => this.alMoverse(p), (m) => this.aviso.set(t(m)));
      this.navegando.set(true);
      this.mapa?.setZoom(17);
    } catch (e) {
      this.error.set(e instanceof Error ? t(e.message) : t('No se pudo iniciar la navegación.'));
    }
  }

  async detener(): Promise<void> {
    this.navegando.set(false);
    await this.mapas.detener();
  }

  abrir(enlace: string): void {
    window.open(enlace, '_blank', 'noopener');
  }

  enlaceWaze(h: Punto) { return this.mapas.enlaceWaze(h); }
  enlaceGoogleMaps(h: Punto) { return this.mapas.enlaceGoogleMaps(h); }

  private alMoverse(p: Punto & { precision: number }): void {
    this.aviso.set(p.precision > 100 ? t('Señal de GPS débil: la posición puede no ser exacta.') : '');
    const ruta = this.ruta(), hotel = this.hotel();
    if (!ruta || !hotel) return;
    this.yo?.setLatLng(p).addTo(this.mapa!);
    this.mapa?.panTo(p);
    if (distancia(p, hotel) <= LLEGADA) {
      this.llegaste.set(true);
      this.progreso.set({ ...avance(ruta, p), restante: 0, siguiente: null, aSiguiente: 0 });
      void this.detener();
      return;
    }
    const a = avance(ruta, p);
    this.progreso.set(a);
    // Un desvío con mala precisión no cuenta: el GPS puede "saltar" de calle
    if (a.desvio > DESVIO_MAXIMO + Math.min(p.precision, 50) && !this.recalculando() &&
        Date.now() - this.ultimoRecalculo > ESPERA_RECALCULO) {
      this.ultimoRecalculo = Date.now();
      this.recalculando.set(true);
      void this.calcular(p).finally(() => this.recalculando.set(false));
    }
  }

  private crearMapa(hotel: UbicacionHotel): void {
    const div = this.contenedor()?.nativeElement;
    if (!div || this.mapa) return;
    this.mapa = L.map(div, { zoomControl: true, attributionControl: true }).setView(hotel, 15);
    // Teselas públicas de OpenStreetMap: requieren mostrar la atribución
    L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>',
    }).addTo(this.mapa);
    L.marker(hotel, { icon: ICONO_HOTEL, title: hotel.nombre }).addTo(this.mapa);
    this.linea = L.polyline([], { color: VERDE, opacity: 0.9, weight: 6 }).addTo(this.mapa);
    this.yo = L.marker(hotel, { icon: ICONO_YO, title: t('Tu ubicación'), zIndexOffset: 1000 });
  }

  private dibujar(ruta: Ruta, origen: Punto, encuadrar: boolean): void {
    if (!this.mapa) return;
    this.linea?.setLatLngs(ruta.puntos);
    this.yo?.setLatLng(origen).addTo(this.mapa);
    if (encuadrar) this.mapa.fitBounds(this.linea!.getBounds(), { padding: [48, 48] });
  }
}
