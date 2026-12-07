import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { ApiSessionService } from '../core/session/api-session.service';
import { SESSION_GATEWAY } from '../core/session/session-gateway';
import { DashboardComponent } from './dashboard/dashboard.component';
import { ReceptionComponent } from './reception/reception.component';
import { MenuComponent } from './kitchen/menu.component';

// Respuestas exclusivamente unitarias: nunca se escriben ni publican datos de prueba.
describe('Carga y estados vacíos de los módulos', () => {
  let http:HttpTestingController;
  beforeEach(()=>{
    TestBed.configureTestingModule({providers:[provideHttpClient(),provideHttpClientTesting(),provideRouter([]),
      {provide:ApiSessionService,useValue:{can:()=>true}},
      {provide:SESSION_GATEWAY,useValue:{user:()=>null}}]});
    http=TestBed.inject(HttpTestingController);
  });
  afterEach(()=>http.verify());
  it('Dashboard conserva los indicadores recibidos, incluidos los ceros', async()=>{
    const fixture=TestBed.createComponent(DashboardComponent);fixture.detectChanges();
    const summary={fecha:'2026-12-06',habitaciones:240,ocupadas:0,enLimpieza:0,llegadasPendientes:0,
      salidasPendientes:0,reservasSinAnticipo:0,pedidosEnCurso:0,facturadoMes:0,comprobantesSinRespuesta:0,comprobantesRechazados:0};
    http.expectOne('/api/reportes/resumen').flush(summary);
    await vi.waitFor(()=>expect(fixture.componentInstance.action.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.componentInstance.summary()).toEqual(summary);
    expect(fixture.nativeElement.textContent).toContain('0 de 240 habitaciones');
    expect(fixture.componentInstance.action.error()).toBe('');
  });
  it('Recepción acepta un día sin llegadas, salidas ni hospedados y envía DateOnly', async()=>{
    const fixture=TestBed.createComponent(ReceptionComponent);fixture.detectChanges();
    const request=http.expectOne(r=>r.url==='/api/recepcion/panel');
    const date=request.request.params.get('fecha');expect(date).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    request.flush({fecha:date,llegadas:[],salidas:[],hospedados:[]});
    await vi.waitFor(()=>expect(fixture.componentInstance.action.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.componentInstance.columns().map(x=>x.items.length)).toEqual([0,0,0]);
    expect(fixture.componentInstance.action.error()).toBe('');
  });
  it('Restaurante solo muestra el estado vacío después de dos respuestas correctas', async()=>{
    const fixture=TestBed.createComponent(MenuComponent);fixture.detectChanges();
    expect(fixture.nativeElement.textContent).not.toContain('No hay productos');
    http.expectOne('/api/categorias-menu?incluirInactivas=true').flush([]);
    http.expectOne('/api/productos-menu?incluirNoDisponibles=true').flush([]);
    await vi.waitFor(()=>expect(fixture.componentInstance.list.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.componentInstance.loaded()).toBe(true);
    expect(fixture.nativeElement.textContent).toContain('No hay productos en esta vista.');
    expect(fixture.componentInstance.list.error()).toBe('');
  });
  it('Restaurante no convierte un 404 en un menú vacío correcto', async()=>{
    const fixture=TestBed.createComponent(MenuComponent);fixture.detectChanges();
    http.expectOne('/api/categorias-menu?incluirInactivas=true').flush(null,{status:404,statusText:'Not Found'});
    http.expectOne('/api/productos-menu?incluirNoDisponibles=true').flush(null,{status:404,statusText:'Not Found'});
    await vi.waitFor(()=>expect(fixture.componentInstance.list.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.componentInstance.list.error()).toContain('función no está disponible');
    expect(fixture.nativeElement.textContent).not.toContain('No hay productos');
    expect(fixture.componentInstance.loaded()).toBe(false);
  });
  it('Restaurante diferencia existencias sin control de cero y disponibilidad', async()=>{
    const fixture=TestBed.createComponent(MenuComponent);fixture.detectChanges();
    http.expectOne('/api/categorias-menu?incluirInactivas=true').flush([{idCategoria:1,nombre:'Categoría unitaria',activa:true,productos:2}]);
    const product={idProducto:1,idCategoria:1,categoria:'Categoría unitaria',nombre:'Producto unitario',descripcion:null,
      precio:1,minutosPreparacion:1,stock:null,codigoCabys:null,disponible:true};
    http.expectOne('/api/productos-menu?incluirNoDisponibles=true').flush([product,{...product,idProducto:2,stock:0,disponible:false}]);
    await vi.waitFor(()=>expect(fixture.componentInstance.list.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.nativeElement.textContent).toContain('Sin control');
    expect(fixture.nativeElement.querySelector('td.out')?.textContent.trim()).toBe('0');
    expect(fixture.componentInstance.visible().map(p=>p.disponible)).toEqual([true,false]);
  });
  it('Dashboard conserva el error 404 y no fabrica indicadores', async()=>{
    const fixture=TestBed.createComponent(DashboardComponent);fixture.detectChanges();
    http.expectOne('/api/reportes/resumen').flush(null,{status:404,statusText:'Not Found'});
    await vi.waitFor(()=>expect(fixture.componentInstance.action.busy()).toBe(false));
    await fixture.whenStable();fixture.detectChanges();
    expect(fixture.componentInstance.summary()).toBeNull();
    expect(fixture.componentInstance.tiles()).toEqual([]);
    expect(fixture.componentInstance.action.error()).toContain('función no está disponible');
  });
});
