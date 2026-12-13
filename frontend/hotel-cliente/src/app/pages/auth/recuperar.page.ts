import { ChangeDetectionStrategy, Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonInput, IonItem, IonSpinner, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-recuperar',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonContent, IonItem, IonInput, IonButton,
    IonSpinner],
  template: `
    <ion-header class="ion-no-border">
      <ion-toolbar color="primary">
        <ion-buttons slot="start"><ion-back-button defaultHref="/login" text="" /></ion-buttons>
      </ion-toolbar>
    </ion-header>
    <ion-content>
      <section class="auth-hero">
        <span class="hc-eyebrow">{{ 'Contraseña' | t }}</span>
        <h1>{{ 'Recuperar acceso' | t }}</h1>
        <p>{{ 'Te enviaremos un enlace para crear una contraseña nueva.' | t }}</p>
      </section>
      <form class="hc-page ion-padding hc-form" (ngSubmit)="enviar()">
        @if (enviado()) {
          <p class="hc-info">{{ 'Si la cuenta existe, en unos minutos recibirás un correo con el enlace. Revisa también la carpeta de spam.' | t }}</p>
          <ion-button expand="block" routerLink="/login">{{ 'Volver a iniciar sesión' | t }}</ion-button>
        } @else {
          <ion-item lines="none">
            <ion-input [label]="'Usuario o correo' | t" labelPlacement="stacked" name="login" [(ngModel)]="login"
              autocapitalize="off" maxlength="150" />
          </ion-item>
          @if (error()) { <p class="hc-error" role="alert">{{ error() }}</p> }
          <ion-button type="submit" expand="block" [disabled]="enviando() || !login.trim()">
            @if (enviando()) { <ion-spinner slot="start" name="crescent" /> }
            {{ 'Enviar enlace' | t }}
          </ion-button>
        }
      </form>
    </ion-content>
  `,
  styleUrl: './auth.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RecuperarPage {
  private readonly api = inject(HotelApiService);
  login = '';
  readonly enviando = signal(false);
  readonly enviado = signal(false);
  readonly error = signal('');

  // La API siempre responde igual (no revela qué cuentas existen)
  async enviar(): Promise<void> {
    this.error.set('');
    this.enviando.set(true);
    try {
      await this.api.recuperarPassword(this.login.trim());
      this.enviado.set(true);
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
