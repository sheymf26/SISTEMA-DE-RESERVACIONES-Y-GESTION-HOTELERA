import { HttpErrorResponse } from '@angular/common/http';
import { signal } from '@angular/core';

// Aviso global de "quedó pendiente del Jefe General": lo muestra el shell aunque el diálogo ya se haya cerrado
export const approvalNotice = signal<{ code: string; message: string } | null>(null);

export function approvalCode(id: number): string {
  return `APR-${String(id).padStart(6, '0')}`;
}

export function announceApproval(id: number, message?: string | null): void {
  const code = approvalCode(id);
  approvalNotice.set({ code, message: message || `Quedó pendiente del Jefe General (${code}).` });
}

// 409 "Aprobación requerida": los demás datos se guardaron y el valor sensible espera al Jefe General
export function pendingApproval(error: unknown): number | null {
  if (!(error instanceof HttpErrorResponse) || error.status !== 409) return null;
  const id = error.error?.idSolicitudAprobacion;
  return typeof id === 'number' ? id : null;
}
