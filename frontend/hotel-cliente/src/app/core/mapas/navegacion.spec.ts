import { beforeEach, describe, expect, it } from 'vitest';
import { idioma } from '../i18n/idioma';
import { avance, distancia, instruccion, rutaDesdeOsrm, textoDistancia, textoDuracion } from './navegacion';

// Ruta en L de ejemplo: ~1,1 km al norte y luego ~1,1 km al este, con un giro a la derecha en la esquina
const osrm = {
  code: 'Ok',
  routes: [{
    distance: 2200, duration: 300,
    geometry: { coordinates: [[-84.10, 9.90], [-84.10, 9.905], [-84.10, 9.91], [-84.095, 9.91], [-84.09, 9.91]] },
    legs: [{ steps: [
      { name: 'Calle 1', maneuver: { type: 'depart', location: [-84.10, 9.90] } },
      { name: 'Avenida 2', maneuver: { type: 'turn', modifier: 'right', location: [-84.10, 9.91] } },
      { name: '', maneuver: { type: 'arrive', location: [-84.09, 9.91] } },
    ] }],
  }],
};

describe('navegación al hotel', () => {
  // Estas pruebas revisan los textos en español
  beforeEach(() => idioma.set('es'));

  it('mide distancias reales (0,01° de latitud ≈ 1,11 km)', () => {
    expect(distancia({ lat: 9.90, lng: -84.10 }, { lat: 9.91, lng: -84.10 })).toBeCloseTo(1112, -1);
  });

  it('convierte la respuesta de OSRM en pasos en español', () => {
    const r = rutaDesdeOsrm(osrm);
    expect(r.puntos).toHaveLength(5);
    expect(r.pasos.map((p) => p.texto)).toEqual(['Sal por Calle 1', 'Gira a la derecha en Avenida 2', 'Llegaste al hotel']);
    expect(r.pasos[1].indice).toBe(2);
  });

  it('sigue al usuario: maniobra próxima, distancia hasta ella y lo que falta', () => {
    const r = rutaDesdeOsrm(osrm);
    const a = avance(r, { lat: 9.905, lng: -84.10 }); // a medio camino del primer tramo
    expect(a.desvio).toBeLessThan(1);
    expect(a.siguiente?.texto).toBe('Gira a la derecha en Avenida 2');
    expect(a.aSiguiente).toBeCloseTo(556, -1);
    expect(a.restante).toBeGreaterThan(1600);
    expect(a.restante).toBeLessThan(1700);
  });

  it('detecta el desvío de la ruta', () => {
    const r = rutaDesdeOsrm(osrm);
    expect(avance(r, { lat: 9.905, lng: -84.099 }).desvio).toBeGreaterThan(100);
  });

  it('rechaza una respuesta sin ruta', () => {
    expect(() => rutaDesdeOsrm({ code: 'NoRoute', routes: [] })).toThrow(/No se encontró una ruta/);
  });

  it('redacta rotondas, bifurcaciones y textos de distancia y tiempo', () => {
    expect(instruccion('roundabout', 'right', 'Ruta 1', 2)).toBe('En la rotonda, toma la 2.ª salida hacia Ruta 1');
    expect(instruccion('fork', 'slight left', '')).toBe('En la bifurcación, mantente a la izquierda');
    expect(textoDistancia(347)).toBe('350 m');
    expect(textoDistancia(2450)).toMatch(/^2[,.]5 km$/);
    expect(textoDuracion(3900)).toBe('1 h 5 min');
  });
});
