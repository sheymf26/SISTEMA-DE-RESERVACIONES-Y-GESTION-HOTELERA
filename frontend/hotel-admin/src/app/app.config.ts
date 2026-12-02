import {
  ApplicationConfig,
  inject,
  isDevMode,
  provideAppInitializer,
  provideBrowserGlobalErrorListeners,
} from '@angular/core';
import { provideRouter, withInMemoryScrolling } from '@angular/router';
import { provideIonicAngular } from '@ionic/angular';
import { Capacitor } from '@capacitor/core';
import { provideServiceWorker } from '@angular/service-worker';
import { PublicConfigurationService } from './core/config/public-configuration.service';
import { apiEndpointInterceptor } from './core/config/api-endpoint.interceptor';
import { routes } from './app.routes';
import { sessionProvider } from './core/session/session-provider';
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { apiInterceptor } from './core/session/api.interceptor';

export const appConfig: ApplicationConfig = {
  providers: [
    provideBrowserGlobalErrorListeners(),
    provideIonicAngular({ mode: 'md' }),
    provideRouter(
      routes,
      withInMemoryScrolling({ scrollPositionRestoration: 'top' }),
    ),
    provideHttpClient(withInterceptors([apiInterceptor, apiEndpointInterceptor])),
    provideAppInitializer(() => inject(PublicConfigurationService).initialize()),
    provideServiceWorker('ngsw-worker.js', {
      enabled: !isDevMode() && !Capacitor.isNativePlatform(),
      registrationStrategy: 'registerWhenStable:30000',
    }),
    sessionProvider,
  ],
};
