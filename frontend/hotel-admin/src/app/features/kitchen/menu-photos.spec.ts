import { TestBed } from '@angular/core/testing';
import { of } from 'rxjs';
import { describe, expect, it } from 'vitest';
import { ApiSessionService } from '../../core/session/api-session.service';
import { KitchenApiService } from './kitchen-api.service';
import { MenuComponent } from './menu.component';
import { menuPhoto, menuPhotos } from './menu-photos';

describe('Fotografías ilustrativas del menú', () => {
  it('conserva la atribución de las 37 fotografías locales y admite nombres con tildes o espacios', () => {
    expect(menuPhotos).toHaveLength(37);
    expect(new Set(menuPhotos.map(p => p.nombre)).size).toBe(37);
    expect(menuPhoto('  CAFE   NEGRO ')).toBe(menuPhoto('Café negro'));
    for (const photo of menuPhotos) {
      expect(photo.archivo).toMatch(/^assets\/presentacion\/menu\/[a-z-]+\.jpg$/);
      expect(new URL(photo.fuente).hostname).toBe('commons.wikimedia.org');
      expect(new URL(photo.licenciaURL).hostname).toBe('creativecommons.org');
      expect(photo.autor.length).toBeGreaterThan(0);
    }
  });
  it('no asigna una fotografía incorrecta a productos desconocidos', () => {
    expect(menuPhoto('Producto nuevo sin fotografía')).toBeNull();
  });
  it('muestra imágenes y créditos sin habilitar edición ni ocultar productos sin fotografía', async () => {
    const base = { idCategoria: 1, categoria: 'Bebidas', descripcion: 'Prueba', precio: 1000,
      minutosPreparacion: 5, stock: null, codigoCabys: null, disponible: true };
    TestBed.configureTestingModule({ providers: [
      { provide: ApiSessionService, useValue: { can: () => false } },
      { provide: KitchenApiService, useValue: {
        categories: () => of([]),
        products: () => of([{ ...base, idProducto: 1, nombre: 'Café negro' },
          { ...base, idProducto: 2, nombre: 'Producto nuevo sin fotografía' }]),
      } },
    ] });
    const fixture = TestBed.createComponent(MenuComponent);
    await fixture.componentInstance.load();
    expect(fixture.componentInstance.list.error()).toBe('');
    fixture.detectChanges();
    await fixture.whenStable();
    fixture.detectChanges();
    const element: HTMLElement = fixture.nativeElement;
    const image = element.querySelector('img')!;
    expect(image.getAttribute('src')).toBe(menuPhoto('Café negro')!.archivo);
    expect(image.getAttribute('alt')).toContain('ilustrativa');
    expect(element.querySelectorAll('figcaption a')).toHaveLength(2);
    expect(element.querySelectorAll('tbody tr')).toHaveLength(2);
    expect(element.querySelectorAll('input[type=checkbox]:disabled')).toHaveLength(2);
    fixture.destroy();
    TestBed.resetTestingModule();
  });
});
