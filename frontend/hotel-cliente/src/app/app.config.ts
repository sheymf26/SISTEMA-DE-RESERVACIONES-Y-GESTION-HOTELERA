import { registerLocaleData } from '@angular/common';
import localeEsCr from '@angular/common/locales/es-CR';
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import {
  ApplicationConfig, LOCALE_ID, inject, provideAppInitializer, provideBrowserGlobalErrorListeners,
} from '@angular/core';
import { PreloadAllModules, RouteReuseStrategy, provideRouter, withComponentInputBinding, withPreloading } from '@angular/router';
import { IonicRouteStrategy, provideIonicAngular } from '@ionic/angular';
import { routes } from './app.routes';
import { apiEndpointInterceptor } from './core/config/api-endpoint.interceptor';
import { PublicConfigurationService } from './core/config/public-configuration.service';
import { authInterceptor } from './core/session/auth.interceptor';
import { SessionService } from './core/session/session.service';

registerLocaleData(localeEsCr);

export const appConfig: ApplicationConfig = {
  providers: [
    provideBrowserGlobalErrorListeners(),
    { provide: LOCALE_ID, useValue: 'es-CR' },
    // Ionic conserva las páginas de las pestañas al navegar (como una app nativa)
    { provide: RouteReuseStrategy, useClass: IonicRouteStrategy },
    provideIonicAngular({ mode: 'md' }),
    provideRouter(routes, withComponentInputBinding(), withPreloading(PreloadAllModules)),
    provideHttpClient(withInterceptors([authInterceptor, apiEndpointInterceptor])),
    // Primero la dirección de la API; luego, si hay sesión guardada, se restaura antes de mostrar la app
    provideAppInitializer(async () => {
      const session = inject(SessionService);
      await inject(PublicConfigurationService).initialize();
      await session.restaurar();
    }),
  ],
};
