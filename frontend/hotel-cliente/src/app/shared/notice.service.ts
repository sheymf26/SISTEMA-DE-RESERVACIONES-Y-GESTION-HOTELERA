import { Injectable, inject } from '@angular/core';
import { AlertController, ToastController } from '@ionic/angular';
import { t } from '../core/i18n/idioma';

// Avisos breves (toast) y confirmaciones (alert) con el mismo estilo en toda la app
@Injectable({ providedIn: 'root' })
export class NoticeService {
  private readonly toasts = inject(ToastController);
  private readonly alerts = inject(AlertController);

  async ok(message: string): Promise<void> {
    const aviso = await this.toasts.create({ message, duration: 2500, color: 'primary', position: 'bottom' });
    await aviso.present();
  }

  async error(message: string): Promise<void> {
    const aviso = await this.toasts.create({ message, duration: 4000, color: 'danger', position: 'bottom' });
    await aviso.present();
  }

  async confirm(header: string, message: string, ok?: string): Promise<boolean> {
    const a = await this.alerts.create({
      header, message,
      buttons: [{ text: t('Volver'), role: 'cancel' }, { text: ok ?? t('Confirmar'), role: 'confirm' }],
    });
    await a.present();
    return (await a.onDidDismiss()).role === 'confirm';
  }

  // Confirmación que pide un texto (por ejemplo, el motivo de una cancelación)
  async prompt(header: string, message: string, placeholder: string, ok?: string): Promise<string | null> {
    const a = await this.alerts.create({
      header, message,
      inputs: [{ name: 'texto', type: 'textarea', placeholder, attributes: { maxlength: 300 } }],
      buttons: [{ text: t('Volver'), role: 'cancel' }, { text: ok ?? t('Confirmar'), role: 'confirm' }],
    });
    await a.present();
    const r = await a.onDidDismiss<{ values: { texto: string } }>();
    return r.role === 'confirm' ? (r.data?.values.texto ?? '').trim() : null;
  }
}
