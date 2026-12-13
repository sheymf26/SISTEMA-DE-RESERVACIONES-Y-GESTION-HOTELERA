import { isDevMode, signal } from '@angular/core';
import { EN } from './en';

// Idiomas de la app. El texto en español es la clave: si falta la traducción se muestra en español
export type Idioma = 'es' | 'en';

const CLAVE = 'hc_idioma';

// La primera vez se toma el idioma del teléfono; después, el que eligió el huésped
function inicial(): Idioma {
  try {
    const guardado = localStorage.getItem(CLAVE);
    if (guardado === 'es' || guardado === 'en') return guardado;
  } catch { /* sin almacenamiento: se usa el del teléfono */ }
  return typeof navigator !== 'undefined' && navigator.language?.toLowerCase().startsWith('en') ? 'en' : 'es';
}

// Es una señal: las pantallas que la leen (pipe t, formatos, estados) se actualizan al cambiar de idioma
export const idioma = signal<Idioma>(inicial());

export function cambiarIdioma(nuevo: Idioma): void {
  idioma.set(nuevo);
  try { localStorage.setItem(CLAVE, nuevo); } catch { /* se mantiene solo en esta sesión */ }
  if (typeof document !== 'undefined') document.documentElement.lang = nuevo;
}

// Formato regional de montos y fechas
export const locale = (): string => (idioma() === 'en' ? 'en-US' : 'es-CR');

const avisados = new Set<string>();

// t('Hola, {nombre}', { nombre }) -> texto en el idioma actual con los valores puestos
export function t(texto: string, valores?: Record<string, string | number | null | undefined>): string {
  let base = texto;
  if (idioma() === 'en') {
    const traducido = EN[texto];
    if (traducido !== undefined) base = traducido;
    else if (isDevMode() && texto && !avisados.has(texto)) {
      avisados.add(texto);
      console.warn('[i18n] Falta traducción:', texto);
    }
  }
  return valores ? base.replace(/\{(\w+)\}/g, (m, k: string) => (k in valores ? String(valores[k] ?? '') : m)) : base;
}

if (typeof document !== 'undefined') document.documentElement.lang = idioma();
