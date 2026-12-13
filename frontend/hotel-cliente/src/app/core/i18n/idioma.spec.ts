import { HttpErrorResponse } from '@angular/common/http';
import { afterEach, describe, expect, it } from 'vitest';
import { apiError } from '../api/errors';
import { instruccion, textoDistancia } from '../mapas/navegacion';
import { money } from '../../shared/format';
import { estadoReserva } from '../../shared/labels';
import { cambiarIdioma, idioma, t } from './idioma';

const errorApi = (detail: string, status = 409) => new HttpErrorResponse({ status, error: { detail } });

describe('Idioma de la app', () => {
  afterEach(() => cambiarIdioma('es'));

  it('en español devuelve el mismo texto con sus valores', () => {
    cambiarIdioma('es');
    expect(t('Habitación {n}', { n: 204 })).toBe('Habitación 204');
  });

  it('en inglés traduce y pone los valores', () => {
    cambiarIdioma('en');
    expect(t('Habitación {n}', { n: 204 })).toBe('Room 204');
    expect(estadoReserva('CONFIRMADA')).toBe('Confirmed');
  });

  it('sin traducción muestra el texto en español', () => {
    cambiarIdioma('en');
    expect(t('Texto que no está en el diccionario')).toBe('Texto que no está en el diccionario');
  });

  it('recuerda la elección en el teléfono', () => {
    cambiarIdioma('en');
    expect(localStorage.getItem('hc_idioma')).toBe('en');
    expect(idioma()).toBe('en');
  });

  it('traduce los errores del servidor por su texto, y los variables con patrón', () => {
    cambiarIdioma('en');
    expect(apiError(errorApi('La reservación no existe.', 404))).toBe('The booking does not exist.');
    expect(apiError(errorApi('El cliente no existe.', 404))).toBe('The guest does not exist.');
    expect(apiError(errorApi('La estadía mínima es de 2 noche(s).', 400))).toBe('The minimum stay is 2 night(s).');
    expect(apiError(errorApi('Mensaje nuevo del servidor.'))).toBe('Mensaje nuevo del servidor.');
    cambiarIdioma('es');
    expect(apiError(errorApi('La reservación no existe.', 404))).toBe('La reservación no existe.');
  });

  it('las indicaciones y los formatos siguen el idioma', () => {
    cambiarIdioma('en');
    expect(instruccion('turn', 'right', 'Avenida 2')).toBe('Turn right onto Avenida 2');
    expect(instruccion('roundabout', 'right', 'Ruta 32', 3)).toBe('At the roundabout, take the 3rd exit toward Ruta 32');
    expect(textoDistancia(1500)).toBe('1.5 km');
    expect(money(37290)).toBe('₡37,290.00');
  });
});
