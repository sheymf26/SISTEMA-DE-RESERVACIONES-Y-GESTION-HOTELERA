import { ChangeDetectionStrategy, Component, inject } from '@angular/core';
import { Router, RouterLink } from '@angular/router';
import {
  IonButton, IonContent, IonHeader, IonIcon, IonItem, IonLabel, IonList, IonSelect, IonSelectOption, IonTitle, IonToolbar,
} from '@ionic/angular';
import { Idioma, cambiarIdioma, idioma, t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';
import { SessionService } from '../../core/session/session.service';
import { NoticeService } from '../../shared/notice.service';

@Component({
  selector: 'app-cuenta',
  imports: [RouterLink, TPipe, IonSelect, IonSelectOption, IonHeader, IonToolbar, IonTitle, IonContent, IonList, IonItem, IonIcon, IonLabel, IonButton],
  template: `
    <ion-header>
      <ion-toolbar><ion-title>{{ 'Mi cuenta' | t }}</ion-title></ion-toolbar>
    </ion-header>
    <ion-content class="ion-padding">
      <div class="hc-page">
        @if (session.usuario(); as u) {
          <section class="hc-card perfil">
            <ion-icon name="person-circle-outline" aria-hidden="true" />
            <div>
              <h2>{{ u.nombre }} {{ u.apellidos }}</h2>
              <p class="hc-muted">{{ u.correo }} · {{ u.nombreUsuario }}</p>
            </div>
          </section>

          <ion-list lines="full" class="menu">
            <ion-item button detail routerLink="/perfil">
              <ion-icon slot="start" name="person-outline" /><ion-label>{{ 'Mis datos y contraseña' | t }}</ion-label>
            </ion-item>
            <ion-item button detail routerLink="/facturas">
              <ion-icon slot="start" name="receipt-outline" /><ion-label>{{ 'Mis facturas' | t }}</ion-label>
            </ion-item>
            <ion-item button detail routerLink="/datos-fiscales">
              <ion-icon slot="start" name="document-text-outline" /><ion-label>{{ 'Datos para factura electrónica' | t }}</ion-label>
            </ion-item>
          </ion-list>

          <ion-button expand="block" fill="outline" color="danger" (click)="salir()">
            <ion-icon slot="start" name="log-out-outline" /> {{ 'Cerrar sesión' | t }}
          </ion-button>
        } @else {
          <div class="hc-empty">
            <ion-icon name="person-circle-outline" />
            <p>{{ 'Inicia sesión para ver tus reservas, pagos y facturas.' | t }}</p>
            <ion-button expand="block" routerLink="/login">{{ 'Iniciar sesión' | t }}</ion-button>
            <ion-button expand="block" fill="outline" routerLink="/registro">{{ 'Crear cuenta' | t }}</ion-button>
          </div>
        }

        <!-- Visible con o sin sesión; se recuerda en este teléfono -->
        <ion-list lines="none" class="menu idioma">
          <ion-item>
            <ion-icon slot="start" name="language-outline" aria-hidden="true" />
            <ion-select label="Idioma · Language" interface="popover" [value]="idioma()" (ionChange)="elegirIdioma($event.detail.value)">
              <ion-select-option value="es">Español</ion-select-option>
              <ion-select-option value="en">English</ion-select-option>
            </ion-select>
          </ion-item>
        </ion-list>
      </div>
    </ion-content>
  `,
  styles: `
    .perfil { display: flex; align-items: center; gap: 14px; }
    .perfil ion-icon { font-size: 54px; color: var(--ion-color-primary); }
    .perfil h2 { font-size: 1.15rem; }
    .perfil p { margin: 0; }
    .menu { border-radius: var(--hc-radius); overflow: hidden; border: 1px solid var(--hc-border); margin-bottom: 20px; padding: 0; }
    .menu ion-icon { color: var(--ion-color-primary); }
    .idioma { margin-top: 20px; }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class CuentaPage {
  readonly session = inject(SessionService);
  private readonly router = inject(Router);
  private readonly notice = inject(NoticeService);
  readonly idioma = idioma;

  elegirIdioma(valor: Idioma): void {
    cambiarIdioma(valor);
  }

  async salir(): Promise<void> {
    if (!(await this.notice.confirm(t('Cerrar sesión'), t('¿Quieres cerrar la sesión en este teléfono?'), t('Cerrar sesión')))) return;
    await this.session.cerrar();
    await this.router.navigateByUrl('/inicio', { replaceUrl: true });
  }
}
