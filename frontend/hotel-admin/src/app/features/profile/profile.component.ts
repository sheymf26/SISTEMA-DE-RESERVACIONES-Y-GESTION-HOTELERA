import { PhoneFieldComponent } from '../../shared/phone-field.component';
import { passwordError } from '../../shared/validation';
import { contactError, normalizeContact } from '../../shared/validation';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import {
  ApiSessionService,
  apiError,
} from '../../core/session/api-session.service';
import { UserAvatarComponent } from '../../shared/user-avatar/user-avatar.component';
import {
  PersonalData,
  ProfileApiService,
  UserProfile,
} from './profile-api.service';

@Component({
  selector: 'app-profile',
  imports: [PhoneFieldComponent, FormsModule, UserAvatarComponent],
  templateUrl: './profile.component.html',
  styleUrl: './profile.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class ProfileComponent implements OnInit {
  private readonly api = inject(ProfileApiService);
  private readonly router = inject(Router);
  readonly session = inject(ApiSessionService);
  readonly profile = signal<UserProfile | null>(null);
  readonly loading = signal(false);
  readonly busy = signal(false);
  readonly error = signal('');
  readonly notice = signal('');
  personal: PersonalData = {
    nombre: '',
    apellidos: '',
    correo: '',
    telefono: null,
  };
  username = '';
  currentPassword = '';
  nextPassword = '';
  confirmation = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    this.loading.set(true);
    this.error.set('');
    try {
      this.apply(await firstValueFrom(this.api.get()));
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.loading.set(false);
    }
  }

  async savePersonal(): Promise<void> {
    const error = contactError(this.personal);
    if (error) { this.notice.set(''); this.error.set(error); return; }
    this.personal = normalizeContact(this.personal);
    await this.save(() => firstValueFrom(this.api.edit(this.personal)));
  }

  async saveUsername(): Promise<void> {
    this.username = this.username.trim();
    if (!/^[A-Za-z0-9._-]{4,50}$/.test(this.username)) { this.notice.set(''); this.error.set('El usuario debe tener de 4 a 50 letras, números, puntos o guiones.'); return; }
    await this.save(() => firstValueFrom(this.api.username(this.username)));
  }

  async upload(event: Event): Promise<void> {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = '';
    if (!file) return;
    if (
      !['image/jpeg', 'image/png', 'image/webp'].includes(file.type) ||
      file.size <= 0 ||
      file.size > 5 * 1024 * 1024
    ) {
      this.error.set(
        'Selecciona una fotografía JPG, PNG o WebP de hasta 5 MB.',
      );
      return;
    }
    await this.save(() => firstValueFrom(this.api.photo(file)));
  }

  async password(): Promise<void> {
    if (this.busy()) return;
    this.error.set('');
    this.notice.set('');
    const error = passwordError(this.nextPassword);
    if (error) { this.error.set(error); return; }
    if (this.nextPassword !== this.confirmation) {
      this.error.set('La confirmación de contraseña no coincide.');
      return;
    }
    this.busy.set(true);
    try {
      await this.session.changePassword(
        this.currentPassword,
        this.nextPassword,
        this.confirmation,
      );
      this.currentPassword = this.nextPassword = this.confirmation = '';
      await this.router.navigate(['/login']);
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.busy.set(false);
    }
  }

  private async save(operation: () => Promise<UserProfile>): Promise<void> {
    if (this.busy()) return;
    this.error.set('');
    this.notice.set('');
    this.busy.set(true);
    try {
      const result = await operation();
      this.apply(result);
      this.notice.set('Los cambios se guardaron.');
      await this.session.reloadUser();
    } catch (error) {
      this.error.set(apiError(error));
    } finally {
      this.busy.set(false);
    }
  }

  private apply(profile: UserProfile): void {
    this.profile.set(profile);
    this.personal = {
      nombre: profile.nombre,
      apellidos: profile.apellidos,
      correo: profile.correo,
      telefono: profile.telefono,
    };
    this.username = profile.nombreUsuario;
  }
}
