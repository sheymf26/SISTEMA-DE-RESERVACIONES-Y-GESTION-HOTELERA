import { textError } from '../../shared/validation';
import {
  ChangeDetectionStrategy,
  Component,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import { SESSION_GATEWAY } from '../../core/session/session-gateway';
import { IconComponent } from '../../shared/icon/icon.component';
import { apiError } from '../../core/session/api-session.service';

@Component({
  selector: 'app-login',
  standalone: true,
  imports: [FormsModule, IconComponent, RouterLink],
  templateUrl: './login.component.html',
  styleUrl: './login.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class LoginComponent {
  private readonly session = inject(SESSION_GATEWAY);
  private readonly router = inject(Router);
  readonly showPassword = signal(false);
  readonly submitting = signal(false);
  readonly error = signal('');
  username = '';
  password = '';

  togglePassword(): void {
    this.showPassword.update((visible) => !visible);
  }

  async signIn(): Promise<void> {
    if (this.submitting()) return;
    this.error.set('');
    this.username = this.username.trim();
    const error = textError(this.username, 'el usuario o correo', 150);
    if (error || !this.password || this.password.length > 128) { this.error.set(error ?? 'Indica una contraseña de hasta 128 caracteres.'); return; }
    this.submitting.set(true);
    try {
      const accepted = await this.session.signIn(this.username, this.password);
      this.password = '';
      if (accepted)
        await this.router.navigate([
          this.session.mustChangePassword?.() ? '/mi-perfil' : '/dashboard',
        ]);
      else
        this.error.set(
          'No se pudo iniciar sesión con las credenciales proporcionadas.',
        );
    } catch (error) {
      this.password = '';
      this.error.set(apiError(error));
    } finally {
      this.submitting.set(false);
    }
  }
}
