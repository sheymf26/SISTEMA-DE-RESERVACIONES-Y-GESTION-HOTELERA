import { ChangeDetectionStrategy, Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonInput, IonInputPasswordToggle, IonItem, IonSpinner,
  IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { SessionService } from '../../core/session/session.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-login',
  imports: [TPipe, FormsModule, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonContent, IonItem, IonInput,
    IonInputPasswordToggle, IonButton, IonSpinner],
  templateUrl: './login.page.html',
  styleUrl: './auth.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LoginPage {
  private readonly session = inject(SessionService);
  private readonly router = inject(Router);

  // Pantalla a la que se vuelve después de iniciar sesión (solo rutas internas)
  // Sin ?volver= el router deja el input en undefined: se normaliza a ''
  readonly volver = input('', { transform: (v: string | undefined) => v ?? '' });
  login = '';
  password = '';
  readonly enviando = signal(false);
  readonly error = signal('');

  async entrar(): Promise<void> {
    this.error.set('');
    if (!this.login.trim() || !this.password) return this.error.set(t('Escribe tu usuario o correo y tu contraseña.'));
    this.enviando.set(true);
    try {
      await this.session.iniciar(this.login, this.password);
      this.password = '';
      const destino = this.volver().startsWith('/') && !this.volver().startsWith('//') ? this.volver() : '/inicio';
      await this.router.navigateByUrl(this.session.usuario()?.debeCambiarPassword ? '/perfil' : destino, { replaceUrl: true });
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
