import { Pipe, PipeTransform } from '@angular/core';
import { t } from './idioma';

// {{ 'Mis reservas' | t }} o {{ 'Hola, {nombre}' | t: { nombre } }}
// No es puro: así lee la señal del idioma y la pantalla se redibuja al cambiarlo
@Pipe({ name: 't', pure: false })
export class TPipe implements PipeTransform {
  transform(texto: string, valores?: Record<string, string | number | null | undefined>): string {
    return t(texto, valores);
  }
}
