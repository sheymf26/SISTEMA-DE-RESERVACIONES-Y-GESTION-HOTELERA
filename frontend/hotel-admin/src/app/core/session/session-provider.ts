import { Provider } from '@angular/core';
import { ApiSessionService } from './api-session.service';
import { SESSION_GATEWAY } from './session-gateway';

// Proveedor por defecto: producción solo utiliza la autenticación real.
export const sessionProvider: Provider = {
  provide: SESSION_GATEWAY,
  useExisting: ApiSessionService,
};
