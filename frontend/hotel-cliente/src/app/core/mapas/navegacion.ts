import { idioma, locale, t } from '../i18n/idioma';

// Cálculos de la navegación al hotel, sin dependencias del mapa (se prueban aparte)

export interface Punto { lat: number; lng: number }

export interface Paso {
  texto: string;          // "Gira a la derecha en Avenida 2"
  ubicacion: Punto;       // dónde ocurre la maniobra
  indice: number;         // punto de la ruta más cercano a la maniobra
  tipo: string;           // tipo de maniobra de OSRM (turn, roundabout, arrive...)
  modificador: string | null;
}

export interface Ruta {
  distancia: number;      // metros
  duracion: number;       // segundos
  puntos: Punto[];
  pasos: Paso[];
}

const RADIO_TIERRA = 6371000;
const rad = (g: number) => (g * Math.PI) / 180;

// Distancia en metros entre dos coordenadas (haversine)
export function distancia(a: Punto, b: Punto): number {
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * RADIO_TIERRA * Math.asin(Math.min(1, Math.sqrt(h)));
}

// Distancia de p al segmento a-b, proyectando en un plano local (suficiente para tramos de calle)
function aSegmento(p: Punto, a: Punto, b: Punto): { metros: number; t: number } {
  const k = Math.cos(rad(p.lat)) * RADIO_TIERRA;
  const ax = rad(a.lng) * k, ay = rad(a.lat) * RADIO_TIERRA;
  const bx = rad(b.lng) * k, by = rad(b.lat) * RADIO_TIERRA;
  const px = rad(p.lng) * k, py = rad(p.lat) * RADIO_TIERRA;
  const dx = bx - ax, dy = by - ay;
  const largo = dx * dx + dy * dy;
  const t = largo === 0 ? 0 : Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / largo));
  return { metros: Math.hypot(px - (ax + t * dx), py - (ay + t * dy)), t };
}

export interface Avance {
  desvio: number;         // metros entre el usuario y la ruta
  restante: number;       // metros que faltan por la ruta
  indice: number;         // tramo de la ruta donde está el usuario
  siguiente: Paso | null; // próxima maniobra
  aSiguiente: number;     // metros hasta esa maniobra
}

// Dónde va el usuario sobre la ruta: tramo más cercano, cuánto falta y la próxima maniobra
export function avance(ruta: Ruta, p: Punto): Avance {
  const pts = ruta.puntos;
  if (pts.length < 2) return { desvio: distancia(p, pts[0] ?? p), restante: 0, indice: 0, siguiente: null, aSiguiente: 0 };
  let mejor = { metros: Infinity, t: 0, i: 0 };
  for (let i = 0; i < pts.length - 1; i++) {
    const s = aSegmento(p, pts[i], pts[i + 1]);
    if (s.metros < mejor.metros) mejor = { ...s, i };
  }
  // acumulado[i] = metros desde el usuario hasta el punto i (lo que queda del tramo actual más los siguientes)
  const acumulado: number[] = new Array(pts.length).fill(0);
  let suma = distancia(pts[mejor.i], pts[mejor.i + 1]) * (1 - mejor.t);
  for (let i = mejor.i + 1; i < pts.length; i++) {
    acumulado[i] = suma;
    if (i < pts.length - 1) suma += distancia(pts[i], pts[i + 1]);
  }
  const siguiente = ruta.pasos.find((s) => s.indice > mejor.i && s.tipo !== 'depart') ?? null;
  return {
    desvio: mejor.metros,
    restante: suma,
    indice: mejor.i,
    siguiente,
    aSiguiente: siguiente ? acumulado[siguiente.indice] : suma,
  };
}

const LADOS: Record<string, string> = {
  'uturn': 'Da la vuelta en U', 'sharp right': 'Gira cerrado a la derecha', 'right': 'Gira a la derecha',
  'slight right': 'Gira levemente a la derecha', 'straight': 'Sigue recto', 'slight left': 'Gira levemente a la izquierda',
  'left': 'Gira a la izquierda', 'sharp left': 'Gira cerrado a la izquierda',
};
const lado = (m: string | null) => (m?.includes('left') ? 'izquierda' : 'derecha');

// Maniobra de OSRM (type, modifier, exit) convertida en una indicación en el idioma de la app
export function instruccion(tipo: string, modificador: string | null, calle: string, salida?: number): string {
  return idioma() === 'en' ? instruccionEn(tipo, modificador, calle, salida) : instruccionEs(tipo, modificador, calle, salida);
}

function instruccionEs(tipo: string, modificador: string | null, calle: string, salida?: number): string {
  const por = calle ? ` por ${calle}` : '';
  const en = calle ? ` en ${calle}` : '';
  switch (tipo) {
    case 'depart': return `Sal${por || ' hacia el hotel'}`;
    case 'arrive': return 'Llegaste al hotel';
    case 'roundabout':
    case 'rotary':
      return salida ? `En la rotonda, toma la ${salida}.ª salida${calle ? ' hacia ' + calle : ''}` : `Entra a la rotonda${en}`;
    case 'exit roundabout':
    case 'exit rotary': return `Sal de la rotonda${por}`;
    case 'fork': return `En la bifurcación, mantente a la ${lado(modificador)}${por}`;
    case 'merge': return `Incorpórate${calle ? ' a ' + calle : ''}`;
    case 'on ramp': return `Toma la rampa a la ${lado(modificador)}${calle ? ' hacia ' + calle : ''}`;
    case 'off ramp': return `Toma la salida a la ${lado(modificador)}${calle ? ' hacia ' + calle : ''}`;
    case 'end of road': return `Al final de la calle, gira a la ${lado(modificador)}${en}`;
    case 'continue':
    case 'new name': return modificador && modificador !== 'straight' ? `${LADOS[modificador] ?? 'Continúa'}${en}` : `Continúa${por}`;
    default: return `${(modificador && LADOS[modificador]) || 'Continúa'}${en}`;
  }
}

const TURNS: Record<string, string> = {
  'uturn': 'Make a U-turn', 'sharp right': 'Turn sharp right', 'right': 'Turn right', 'slight right': 'Turn slightly right',
  'straight': 'Go straight', 'slight left': 'Turn slightly left', 'left': 'Turn left', 'sharp left': 'Turn sharp left',
};
const side = (m: string | null) => (m?.includes('left') ? 'left' : 'right');
const ordinal = (n: number) => n + (n % 100 >= 11 && n % 100 <= 13 ? 'th' : ['th', 'st', 'nd', 'rd'][n % 10] ?? 'th');

function instruccionEn(tipo: string, modificador: string | null, calle: string, salida?: number): string {
  const on = calle ? ` on ${calle}` : '';
  const onto = calle ? ` onto ${calle}` : '';
  const toward = calle ? ` toward ${calle}` : '';
  switch (tipo) {
    case 'depart': return calle ? `Head out on ${calle}` : 'Head toward the hotel';
    case 'arrive': return 'You have arrived at the hotel';
    case 'roundabout':
    case 'rotary':
      return salida ? `At the roundabout, take the ${ordinal(salida)} exit${toward}` : `Enter the roundabout${onto}`;
    case 'exit roundabout':
    case 'exit rotary': return `Exit the roundabout${onto}`;
    case 'fork': return `At the fork, keep ${side(modificador)}${on}`;
    case 'merge': return `Merge${onto}`;
    case 'on ramp': return `Take the ramp on the ${side(modificador)}${toward}`;
    case 'off ramp': return `Take the exit on the ${side(modificador)}${toward}`;
    case 'end of road': return `At the end of the road, turn ${side(modificador)}${onto}`;
    case 'continue':
    case 'new name': return modificador && modificador !== 'straight' ? `${TURNS[modificador] ?? 'Continue'}${onto}` : `Continue${on}`;
    default: return `${(modificador && TURNS[modificador]) || 'Continue'}${onto}`;
  }
}

export function textoDistancia(metros: number): string {
  if (metros < 1000) return `${Math.max(10, Math.round(metros / 10) * 10)} m`;
  return `${(metros / 1000).toLocaleString(locale(), { maximumFractionDigits: 1 })} km`;
}

export function textoDuracion(segundos: number): string {
  const min = Math.max(1, Math.round(segundos / 60));
  return min < 60 ? `${min} min` : `${Math.floor(min / 60)} h ${min % 60} min`;
}

// Respuesta de OSRM (route/v1/driving, geometries=geojson, steps=true) convertida en Ruta
export function rutaDesdeOsrm(json: unknown): Ruta {
  const r = (json as { code?: string; routes?: OsrmRuta[] });
  if (r.code !== 'Ok' || !r.routes?.length) throw new Error(t('No se encontró una ruta en carro hasta el hotel.'));
  const ruta = r.routes[0];
  const puntos = ruta.geometry.coordinates.map(([lng, lat]) => ({ lat, lng }));
  const pasos = ruta.legs.flatMap((l) => l.steps).map((s) => {
    const ubicacion = { lng: s.maneuver.location[0], lat: s.maneuver.location[1] };
    let indice = 0, menor = Infinity;
    puntos.forEach((p, i) => {
      const d = distancia(p, ubicacion);
      if (d < menor) { menor = d; indice = i; }
    });
    return {
      texto: instruccion(s.maneuver.type, s.maneuver.modifier ?? null, s.name ?? '', s.maneuver.exit),
      ubicacion, indice, tipo: s.maneuver.type, modificador: s.maneuver.modifier ?? null,
    };
  });
  return { distancia: ruta.distance, duracion: ruta.duration, puntos, pasos };
}

interface OsrmRuta {
  distance: number;
  duration: number;
  geometry: { coordinates: [number, number][] };
  legs: { steps: { name?: string; maneuver: { type: string; modifier?: string; exit?: number; location: [number, number] } }[] }[];
}
