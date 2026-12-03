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
    if (this.submitting() || !this.login.trim()) return;
    await this.send(() =>
      firstValueFrom(this.http.post('/api/auth/recuperar-password', { login: this.login.trim() })),
    );
  }

  async change(): Promise<void> {
    if (this.submitting()) return;
    if (this.password.length < 8 || !/[A-Za-z]/.test(this.password) || !/\d/.test(this.password))
      return this.error.set('La contraseña debe tener al menos 8 caracteres e incluir letras y números.');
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
