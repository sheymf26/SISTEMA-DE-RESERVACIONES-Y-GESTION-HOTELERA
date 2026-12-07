import { ApplicationRef } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { SwUpdate, UnrecoverableStateEvent, VersionEvent } from '@angular/service-worker';
import { of, Subject } from 'rxjs';
import { describe, expect, it, vi } from 'vitest';
import { ApiActivityService } from './api-activity.service';
import { PWA_NAVIGATION, PwaUpdateService } from './pwa-update.service';

describe('Actualización segura de PWA', () => {
  function setup(enabled = true) {
    const versions = new Subject<VersionEvent>();
    const unrecoverable = new Subject<UnrecoverableStateEvent>();
    const navigation = { confirm: vi.fn(() => true), reload: vi.fn(), recover: vi.fn() };
    const checkForUpdate = vi.fn().mockResolvedValue(false);
    TestBed.configureTestingModule({ providers: [
      { provide: SwUpdate, useValue: { isEnabled: enabled, versionUpdates: versions, unrecoverable, checkForUpdate } },
      { provide: ApplicationRef, useValue: { isStable: of(true) } },
      { provide: PWA_NAVIGATION, useValue: navigation },
    ] });
    const service = TestBed.inject(PwaUpdateService);
    const activity = TestBed.inject(ApiActivityService);
    return { service, activity, versions, unrecoverable, navigation, checkForUpdate };
  }

  it('avisa cuando la versión está lista y solo recarga con confirmación del usuario', () => {
    const { service, versions, navigation } = setup();
    versions.next({ type: 'VERSION_READY', currentVersion: { hash: 'old' }, latestVersion: { hash: 'new' } });
    expect(service.state()).toBe('ready');
    expect(navigation.reload).not.toHaveBeenCalled();
    navigation.confirm.mockReturnValueOnce(false);
    service.applyUpdate();
    expect(navigation.reload).not.toHaveBeenCalled();
    service.applyUpdate();
    expect(navigation.reload).toHaveBeenCalledOnce();
  });

  it('conserva el trabajo durante una escritura y permite actualizar al terminar', () => {
    const { service, activity, versions, navigation } = setup();
    versions.next({ type: 'VERSION_READY', currentVersion: { hash: 'old' }, latestVersion: { hash: 'new' } });
    activity.beginWrite();
    service.applyUpdate();
    expect(navigation.confirm).not.toHaveBeenCalled();
    activity.endWrite();
    service.applyUpdate();
    expect(navigation.reload).toHaveBeenCalledOnce();
  });

  it('muestra el fallo de instalación y permite volver a comprobar', async () => {
    const { service, versions, checkForUpdate } = setup();
    versions.next({ type: 'VERSION_INSTALLATION_FAILED', version: { hash: 'new' }, error: 'fallo' });
    expect(service.state()).toBe('failed');
    checkForUpdate.mockResolvedValueOnce(true);
    await service.checkForUpdate(true);
    expect(checkForUpdate).toHaveBeenCalled();
    expect(service.state()).toBe('failed');
  });

  it('recupera una versión irrecuperable únicamente después de avisar al usuario', () => {
    const { service, unrecoverable, navigation } = setup();
    unrecoverable.next({ type: 'UNRECOVERABLE_STATE', reason: 'recurso faltante' });
    expect(service.state()).toBe('unrecoverable');
    expect(navigation.recover).not.toHaveBeenCalled();
    service.applyUpdate();
    expect(navigation.recover).toHaveBeenCalledOnce();
    expect(navigation.reload).not.toHaveBeenCalled();
  });

  it('no consulta versiones en la aplicación nativa o en desarrollo', () => {
    const { service, checkForUpdate } = setup(false);
    expect(service.state()).toBe('none');
    expect(checkForUpdate).not.toHaveBeenCalled();
  });
});
