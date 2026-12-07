import { HttpErrorResponse, provideHttpClient, withInterceptors } from '@angular/common/http';
import { provideHttpClientTesting, HttpTestingController } from '@angular/common/http/testing';
import { HttpClient } from '@angular/common/http';
import { TestBed } from '@angular/core/testing';
import { provideRouter } from '@angular/router';
import { firstValueFrom, TimeoutError } from 'rxjs';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { apiError, ApiSessionService } from './api-session.service';
import { apiInterceptor } from './api.interceptor';

describe('Errores de API sin información sensible', () => {
  afterEach(() => vi.restoreAllMocks());
  it('distingue autenticación, permisos, red y función no publicada', () => {
    expect(apiError(new HttpErrorResponse({status:401}))).toContain('sesión');
    expect(apiError(new HttpErrorResponse({status:403}))).toContain('permiso');
    expect(apiError(new HttpErrorResponse({status:0}))).toContain('conectar');
    expect(apiError(new HttpErrorResponse({status:404}))).toContain('función no está disponible');
  });
  it('distingue los tiempos agotados del error interno', () => {
    for (const error of [new TimeoutError(),new HttpErrorResponse({status:408}),
      new HttpErrorResponse({status:504}),new HttpErrorResponse({status:0,error:{type:'timeout'}})])
      expect(apiError(error)).toContain('tardó demasiado');
    expect(apiError(new HttpErrorResponse({status:503}))).toContain('temporalmente');
    expect(apiError(new HttpErrorResponse({status:500}))).toContain('servidor');
  });
  it('no muestra detalles internos de errores 500 ni elimina mensajes de negocio', () => {
    expect(apiError(new HttpErrorResponse({status:500,error:{detail:'detalle técnico privado'}}))).not.toContain('privado');
    expect(apiError(new HttpErrorResponse({status:404,error:{detail:'La reservación no existe.'}}))).toBe('La reservación no existe.');
  });
  it('diagnostica el endpoint sin registrar token, parámetros, cabeceras ni cuerpo', async () => {
    const log=vi.spyOn(console,'warn').mockImplementation(()=>{});
    TestBed.configureTestingModule({providers:[provideRouter([]),provideHttpClient(withInterceptors([apiInterceptor])),provideHttpClientTesting(),
      {provide:ApiSessionService,useValue:{accessToken:async()=> 'TOKEN_UNITARIO_NO_REAL'}}]});
    const http=TestBed.inject(HttpTestingController);
    const pending=firstValueFrom(TestBed.inject(HttpClient).get('/api/recepcion/panel?dato=PRIVADO')).catch(error=>error);
    await Promise.resolve();await Promise.resolve();
    const request=http.expectOne('/api/recepcion/panel?dato=PRIVADO');
    expect(request.request.headers.has('Authorization')).toBe(true);
    request.flush({detail:'CUERPO_PRIVADO'},{status:404,statusText:'Not Found'});
    await pending;http.verify();
    expect(log).toHaveBeenCalledWith(expect.any(String),{metodo:'GET',ruta:'/api/recepcion/panel',estado:404});
    const output=JSON.stringify(log.mock.calls);
    expect(output).not.toMatch(/TOKEN_UNITARIO|PRIVADO|Authorization/);
  });
});
