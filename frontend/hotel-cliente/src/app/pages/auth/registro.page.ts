import { ChangeDetectionStrategy, Component, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router, RouterLink } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonInput, IonInputPasswordToggle, IonItem, IonSelect,
  IonSelectOption, IonSpinner, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { DatosPersona } from '../../core/api/models';
import { SessionService } from '../../core/session/session.service';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';
import { CampoTelefonoComponent, errorTelefono } from '../../shared/campo-telefono.component';

@Component({
  selector: 'app-registro',
  imports: [TPipe, CampoTelefonoComponent, FormsModule, RouterLink, IonHeader, IonToolbar, IonButtons, IonBackButton, IonContent, IonItem, IonInput,
    IonInputPasswordToggle, IonSelect, IonSelectOption, IonButton, IonSpinner],
  templateUrl: './registro.page.html',
  styleUrl: './auth.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RegistroPage {
  private readonly api = inject(HotelApiService);
  private readonly session = inject(SessionService);
  private readonly router = inject(Router);

  readonly volver = input('', { transform: (v: string | undefined) => v ?? '' });
  persona: DatosPersona = { tipoIdentificacion: 'CEDULA', identificacion: '', nombre: '', apellidos: '', correo: '', telefono: '' };
  nombreUsuario = '';
  password = '';
  confirmacion = '';
  readonly enviando = signal(false);
  readonly error = signal('');

  // Mismas reglas que la API: el detalle de fondo (identificación duplicada, etc.) lo responde la BD
  private validar(): string | null {
    const p = this.persona;
    if (!p.nombre.trim() || !p.apellidos.trim()) return t('Escribe tu nombre y apellidos.');
    if (!p.identificacion.trim()) return t('Escribe tu identificación.');
    if (p.tipoIdentificacion === 'CEDULA' && !/^[1-9][0-9]{8}$/.test(p.identificacion.replace(/[\s-]/g, '')))
      return t('La cédula tiene nueve dígitos, sin guiones (por ejemplo 112345678).');
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(p.correo.trim())) return t('Escribe un correo válido.');
    const telefono = errorTelefono(p.telefono);
    if (telefono) return telefono;
    if (!/^[A-Za-z0-9._-]{4,50}$/.test(this.nombreUsuario)) return t('El usuario debe tener de 4 a 50 letras, números, punto o guion.');
    if (this.password.length < 8 || !/[A-Za-z]/.test(this.password) || !/\d/.test(this.password))
      return t('La contraseña debe tener al menos 8 caracteres, con letras y números.');
    if (this.password !== this.confirmacion) return t('Las contraseñas no coinciden.');
    return null;
  }

  async registrar(): Promise<void> {
    this.error.set('');
    const problema = this.validar();
    if (problema) return this.error.set(problema);
    this.enviando.set(true);
    try {
      const p = this.persona;
      await this.api.registrar({
        tipoIdentificacion: p.tipoIdentificacion,
        identificacion: p.tipoIdentificacion === 'CEDULA' ? p.identificacion.replace(/[\s-]/g, '') : p.identificacion.trim(),
        nombre: p.nombre.trim(),
        apellidos: p.apellidos.trim(),
        correo: p.correo.trim(),
        telefono: p.telefono?.trim() || null,
      }, this.nombreUsuario.trim(), this.password);
      // Cuenta creada: se inicia sesión de una vez
      await this.session.iniciar(this.nombreUsuario, this.password);
      this.password = this.confirmacion = '';
      const destino = this.volver().startsWith('/') && !this.volver().startsWith('//') ? this.volver() : '/inicio';
      await this.router.navigateByUrl(destino, { replaceUrl: true });
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.enviando.set(false);
    }
  }
}
