import { ChangeDetectionStrategy, Component, OnDestroy, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import {
  IonBackButton, IonButton, IonButtons, IonContent, IonHeader, IonIcon, IonInput, IonInputPasswordToggle, IonItem,
  IonSpinner, IonTitle, IonToolbar,
} from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { SessionService } from '../../core/session/session.service';
import { NoticeService } from '../../shared/notice.service';
import { CampoTelefonoComponent, errorTelefono } from '../../shared/campo-telefono.component';
import { t } from '../../core/i18n/idioma';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-perfil',
  imports: [TPipe, CampoTelefonoComponent, FormsModule, IonHeader, IonToolbar, IonButtons, IonBackButton, IonTitle, IonContent, IonItem, IonInput,
    IonInputPasswordToggle, IonButton, IonSpinner, IonIcon],
  templateUrl: './perfil.page.html',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class PerfilPage implements OnInit, OnDestroy {
  private readonly api = inject(HotelApiService);
  private readonly router = inject(Router);
  private readonly notice = inject(NoticeService);
  readonly session = inject(SessionService);

  datos: { nombre: string; apellidos: string; correo: string; telefono: string | null } = { nombre: '', apellidos: '', correo: '', telefono: '' };
  actual = '';
  nueva = '';
  confirmacion = '';
  readonly foto = signal<string | null>(null);
  readonly cargando = signal(true);
  readonly guardando = signal(false);
  readonly cambiando = signal(false);
  readonly error = signal('');
  readonly errorPassword = signal('');

  async ngOnInit(): Promise<void> {
    try {
      const p = await this.api.perfil();
      this.datos = { nombre: p.nombre, apellidos: p.apellidos, correo: p.correo, telefono: p.telefono ?? '' };
      if (p.fotoUrl) await this.cargarFoto();
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  ngOnDestroy(): void {
    const url = this.foto();
    if (url) URL.revokeObjectURL(url);
  }

  private async cargarFoto(): Promise<void> {
    try {
      const anterior = this.foto();
      this.foto.set(URL.createObjectURL(await this.api.foto()));
      if (anterior) URL.revokeObjectURL(anterior);
    } catch {
      // Sin foto se muestra el ícono
    }
  }

  async elegirFoto(evento: Event): Promise<void> {
    const archivo = (evento.target as HTMLInputElement).files?.[0];
    if (!archivo) return;
    if (archivo.size > 5 * 1024 * 1024) return void this.notice.error(t('La foto supera 5 MB.'));
    try {
      await this.api.subirFoto(archivo);
      await this.cargarFoto();
      await this.notice.ok(t('Foto actualizada.'));
    } catch (e) {
      await this.notice.error(apiError(e));
    }
  }

  async guardar(): Promise<void> {
    this.error.set('');
    const d = this.datos;
    if (!d.nombre.trim() || !d.apellidos.trim()) return this.error.set(t('Escribe tu nombre y apellidos.'));
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(d.correo.trim())) return this.error.set(t('Escribe un correo válido.'));
    const telefono = errorTelefono(d.telefono);
    if (telefono) return this.error.set(telefono);
    this.guardando.set(true);
    try {
      await this.api.editarPerfil({ nombre: d.nombre.trim(), apellidos: d.apellidos.trim(), correo: d.correo.trim(),
        telefono: d.telefono?.trim() || null });
      await this.session.recargarUsuario();
      await this.notice.ok(t('Datos actualizados.'));
    } catch (e) {
      this.error.set(apiError(e));
    } finally {
      this.guardando.set(false);
    }
  }

  // Al cambiar la contraseña la API cierra todas las sesiones: se vuelve a iniciar sesión
  async cambiarPassword(): Promise<void> {
    this.errorPassword.set('');
    if (!this.actual) return this.errorPassword.set(t('Escribe tu contraseña actual.'));
    if (this.nueva.length < 8 || !/[A-Za-z]/.test(this.nueva) || !/\d/.test(this.nueva))
      return this.errorPassword.set(t('La contraseña nueva debe tener al menos 8 caracteres, con letras y números.'));
    if (this.nueva !== this.confirmacion) return this.errorPassword.set(t('Las contraseñas no coinciden.'));
    this.cambiando.set(true);
    try {
      await this.api.cambiarPassword(this.actual, this.nueva);
      this.actual = this.nueva = this.confirmacion = '';
      this.session.limpiar();
      await this.notice.ok(t('Contraseña cambiada. Inicia sesión de nuevo.'));
      await this.router.navigateByUrl('/login', { replaceUrl: true });
    } catch (e) {
      this.errorPassword.set(apiError(e));
    } finally {
      this.cambiando.set(false);
    }
  }
}
