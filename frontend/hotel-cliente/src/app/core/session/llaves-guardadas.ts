// Tokens de la llave digital guardados en el teléfono. La API solo los entrega al emitir la llave
// (la BD guarda el SHA-256), así que si se pierden hay que emitir otra, lo que revoca la anterior
const PREFIJO = 'hc_llave_';

interface LlaveGuardada { token: string; validaHasta: string }

export function guardarLlave(idTarjeta: number, token: string, validaHasta: string): void {
  localStorage.setItem(PREFIJO + idTarjeta, JSON.stringify({ token, validaHasta } satisfies LlaveGuardada));
}

export function tokenLlave(idTarjeta: number): string | null {
  try {
    const guardada = JSON.parse(localStorage.getItem(PREFIJO + idTarjeta) ?? 'null') as LlaveGuardada | null;
    return guardada?.token ?? null;
  } catch {
    return null;
  }
}

export function olvidarLlave(idTarjeta: number): void {
  localStorage.removeItem(PREFIJO + idTarjeta);
}

// Al cerrar sesión no queda ninguna llave en el teléfono
export function olvidarLlaves(): void {
  for (const clave of Object.keys(localStorage)) if (clave.startsWith(PREFIJO)) localStorage.removeItem(clave);
}

// Las que ya no aparecen como vigentes en la API (revocadas desde Recepción, check-out, vencidas)
export function conservarSolo(vigentes: number[]): void {
  for (const clave of Object.keys(localStorage)) {
    if (clave.startsWith(PREFIJO) && !vigentes.includes(Number(clave.slice(PREFIJO.length)))) localStorage.removeItem(clave);
  }
}
