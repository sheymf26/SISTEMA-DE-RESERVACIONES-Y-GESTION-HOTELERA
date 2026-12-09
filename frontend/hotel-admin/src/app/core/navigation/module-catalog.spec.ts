import { HttpErrorResponse } from '@angular/common/http';
import { afterEach, describe, expect, it } from 'vitest';
import { ApiAction } from '../../shared/action';
import { approvalNotice } from '../../shared/approval/approval';
import { HOTEL_MODULES, canAccessModule } from './module-catalog';

type Perm = { modulo: string; puedeVer: boolean; puedeEditar?: boolean; puedeAnular?: boolean };
const view = (...codes: string[]): Perm[] => codes.map((modulo) => ({ modulo, puedeVer: true }));
const visible = (permissions: Perm[]) =>
  HOTEL_MODULES.filter((m) => canAccessModule(m, [], permissions))
    .map((m) => m.path)
    .filter((p) => !['dashboard', 'mi-perfil', 'notificaciones'].includes(p));

describe('Menú según los permisos de los módulos 012', () => {
  it('la camarista ve solo Limpieza y Mantenimiento', () => {
    expect(visible(view('LIMPIEZA', 'MANTENIMIENTO'))).toEqual(['limpieza', 'mantenimiento']);
  });

  it('el bartender ve solo Coctelería y el encargado solo Parqueos', () => {
    expect(visible(view('COCTELERIA'))).toEqual(['cocteleria']);
    expect(visible(view('PARQUEO'))).toEqual(['parqueos']);
  });

  it('un empleado con varios roles ve la suma', () => {
    expect(visible(view('COCTELERIA', 'COTIZACIONES'))).toEqual(['cotizaciones', 'cocteleria']);
  });

  it('quien edita algo que pasa por el Jefe ve Aprobaciones (Mis solicitudes)', () => {
    expect(visible([{ modulo: 'COCINA', puedeVer: true, puedeEditar: true }])).toContain('aprobaciones');
    expect(visible(view('COCINA'))).not.toContain('aprobaciones');
  });
});

describe('Aviso de aprobación pendiente', () => {
  afterEach(() => approvalNotice.set(null));

  it('un 409 con idSolicitudAprobacion no es un error: avisa y continúa', async () => {
    const action = new ApiAction();
    const ok = await action.run(() =>
      Promise.reject(
        new HttpErrorResponse({
          status: 409,
          error: { detail: 'El cambio requiere aprobación del Jefe General.', idSolicitudAprobacion: 123 },
        }),
      ),
    );
    expect(ok).toBe(true);
    expect(action.error()).toBe('');
    expect(approvalNotice()?.code).toBe('APR-000123');
  });

  it('un 409 sin solicitud sigue siendo un error', async () => {
    const action = new ApiAction();
    const ok = await action.run(() =>
      Promise.reject(new HttpErrorResponse({ status: 409, error: { detail: 'El espacio ya está ocupado.' } })),
    );
    expect(ok).toBe(false);
    expect(action.error()).toBe('El espacio ya está ocupado.');
    expect(approvalNotice()).toBeNull();
  });
});
