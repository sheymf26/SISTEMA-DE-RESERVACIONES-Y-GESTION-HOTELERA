import { textError, passwordError } from '../../shared/validation';
import { HttpClient } from '@angular/common/http';
import {
  ChangeDetectionStrategy,
  Component,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { apiError } from '../../core/session/api-session.service';
import { IconComponent } from '../../shared/icon/icon.component';

// "Olvidé mi contraseña" (pide el enlace) y /restablecer-password (usa el token del correo)
@Component({
  selector: 'app-password-recovery',
  standalone: true,
  imports: [FormsModule, RouterLink, IconComponent],
  templateUrl: './password-recovery.component.html',
  styleUrls: ['./login.component.scss', './password-recovery.component.scss'],
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PasswordRecoveryComponent {
  private readonly http = inject(HttpClient);
  private readonly route = inject(ActivatedRoute).snapshot;
  readonly token = this.route.queryParamMap.get('token') ?? '';
  readonly reset = this.route.routeConfig?.path === 'restablecer-password';
  readonly submitting = signal(false);
  readonly error = signal('');
  readonly done = signal(false);
  readonly showPassword = signal(false);
  login = '';
  password = '';
  confirmation = '';

  async request(): Promise<void> {
    if (this.submitting()) return;
    const error = textError(this.login, 'el usuario o correo', 150);
    if (error) return this.error.set(error);
    await this.send(() =>
      firstValueFrom(this.http.post('/api/auth/recuperar-password', { login: this.login.trim() })),
    );
  }

  async change(): Promise<void> {
    if (this.submitting()) return;
    const error = passwordError(this.password);
    if (error) return this.error.set(error);
    if (!this.token || this.token.length > 100) return this.error.set('El enlace de recuperación no es válido; solicita otro.');
    if (this.password !== this.confirmation) return this.error.set('Las contraseñas no coinciden.');
    await this.send(() =>
      firstValueFrom(
        this.http.post('/api/auth/restablecer-password', { token: this.token, passwordNueva: this.password }),
      ),
    );
    this.password = '';
    this.confirmation = '';
  }

  private async send(work: () => Promise<unknown>): Promise<void> {
    this.error.set('');
    this.submitting.set(true);
    try {
      await work();
      this.done.set(true);
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.submitting.set(false);
    }
  }
}
