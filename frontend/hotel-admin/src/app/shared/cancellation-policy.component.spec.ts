import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { TestBed } from '@angular/core/testing';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { CancellationPolicyComponent, PolicyAcceptance } from './cancellation-policy.component';

describe('Comunicación de política de cancelaciones', () => {
  let http: HttpTestingController;
  beforeEach(() => {
    TestBed.configureTestingModule({ providers: [provideHttpClient(), provideHttpClientTesting()] });
    http = TestBed.inject(HttpTestingController);
  });
  afterEach(() => http.verify());
  it('requiere una acción explícita y conserva la versión recibida del backend', () => {
    const fixture = TestBed.createComponent(CancellationPolicyComponent);
    const values: (PolicyAcceptance | null)[] = [];
    fixture.componentInstance.changed.subscribe(v => values.push(v));
    fixture.detectChanges();
    http.expectOne('/api/politicas-cancelacion/vigente').flush({ version: 2, descripcion: 'Política real recibida de la API' });
    fixture.detectChanges();
    expect(values).toEqual([null]);
    expect(fixture.nativeElement.textContent).toContain('Política real recibida de la API');
    expect(fixture.componentInstance.accepted()).toBe(false);
    fixture.componentInstance.accept(true);
    expect(values.at(-1)).toEqual({ version: 2, acepta: true });
    fixture.componentInstance.accept(false);
    expect(values.at(-1)).toEqual({ version: 2, acepta: false });
  });
  it('un fallo de conexión no inventa una política ni mantiene una aceptación anterior', () => {
    const fixture = TestBed.createComponent(CancellationPolicyComponent);
    const values: (PolicyAcceptance | null)[] = [];
    fixture.componentInstance.changed.subscribe(v => values.push(v));
    fixture.detectChanges();
    http.expectOne('/api/politicas-cancelacion/vigente').flush({ version: 2, descripcion: 'Política' });
    fixture.componentInstance.accept(true);
    fixture.componentInstance.load();
    http.expectOne('/api/politicas-cancelacion/vigente').flush({}, { status: 503, statusText: 'Unavailable' });
    fixture.detectChanges();
    expect(values.at(-1)).toBeNull();
    expect(fixture.componentInstance.policy()).toBeNull();
    expect(fixture.nativeElement.querySelector('input[type=checkbox]')).toBeNull();
    expect(fixture.nativeElement.querySelector('[role=alert]')).not.toBeNull();
  });
});
