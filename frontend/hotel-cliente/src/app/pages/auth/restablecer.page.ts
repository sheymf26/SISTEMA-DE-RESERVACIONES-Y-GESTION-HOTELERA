import { ChangeDetectionStrategy, Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import {
  IonButton, IonContent, IonHeader, IonInput, IonInputPasswordToggle, IonItem, IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { SessionService } from '../../core/session/session.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

// Destino del enlace del correo: /restablecer-password?token=...
@Component({
  selector: 'app-restablecer',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonTitle, IonContent, IonItem, IonInput, IonInputPasswordToggle,
    IonButton, IonSpinner],
  template: `
    <ion-header>
      <ion-toolbar color="primary"><ion-title>{{ 'Nueva contraseña' | t }}</ion-title></ion-toolbar>
    </ion-header>
    <ion-content>
      <form class="hc-page ion-padding hc-form" (ngSubmit)="guardar()">
        @if (listo()) {
          <p class="hc-info">{{ 'Tu contraseña se cambió. Ya puedes iniciar sesión con la nueva.' | t }}</p>
          <ion-button expand="block" routerLink="/login">{{ 'Iniciar sesión' | t }}</ion-button>
        } @else if (!token()) {
          <p class="hc-error">{{ 'El enlace no es válido. Pide uno nuevo desde “¿Olvidaste tu contraseña?”.' | t }}</p>
          <ion-button expand="block" routerLink="/recuperar">{{ 'Pedir un enlace nuevo' | t }}</ion-button>
        } @else {
          <ion-item lines="none">
            <ion-input [label]="'Contraseña nueva' | t" labelPlacement="stacked" type="password" name="password" [(ngModel)]="password"
              autocomplete="new-password" maxlength="128" [helperText]="'Mínimo 8 caracteres, con letras y números.' | t">
              <ion-input-password-toggle slot="end" />
            </ion-input>
          </ion-item>
          <ion-item lines="none">
            <ion-input [label]="'Confirmar contraseña' | t" labelPlacement="stacked" type="password" name="confirmacion"
              [(ngModel)]="confirmacion" autocomplete="new-password" maxlength="128" />
          </ion-item>
          @if (error()) { <p class="hc-error" role="alert">{{ error() }}</p> }
          <ion-button type="submit" expand="block" [disabled]="enviando()">
            @if (enviando()) { <ion-spinner slot="start" name="crescent" /> }
            {{ 'Guardar contraseña' | t }}
          </ion-button>
        }
      </form>
    </ion-content>
  `,
  styles: 'form { padding-top: 24px; }',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RestablecerPage {
  private readonly api = inject(HotelApiService);
  private readonly session = inject(SessionService);
  readonly token = input('', { transform: (v: string | undefined) => v ?? '' });
  password = '';
  confirmacion = '';
  readonly enviando = signal(false);
  readonly listo = signal(false);
  readonly error = signal('');

  async guardar(): Promise<void> {
    this.error.set('');
    if (this.password.length < 8 || !/[A-Za-z]/.test(this.password) || !/\d/.test(this.password))
      return this.error.set(t('La contraseña debe tener al menos 8 caracteres, con letras y números.'));
    if (this.password !== this.confirmacion) return this.error.set(t('Las contraseñas no coinciden.'));
    this.enviando.set(true);
    try {
      await this.api.restablecerPassword(this.token(), this.password);
      // La API cierra todas las sesiones de la cuenta
      this.session.limpiar();
      this.password = this.confirmacion = '';
      this.listo.set(true);
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
