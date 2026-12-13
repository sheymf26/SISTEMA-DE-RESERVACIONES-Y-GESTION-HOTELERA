import { Injectable, inject } from '@angular/core';
import { AlertController, ToastController } from '@ionic/angular';

// Avisos breves (toast) y confirmaciones (alert) con el mismo estilo en toda la app
@Injectable({ providedIn: 'root' })
export class NoticeService {
  private readonly toasts = inject(ToastController);
  private readonly alerts = inject(AlertController);

  async ok(message: string): Promise<void> {
    const t = await this.toasts.create({ message, duration: 2500, color: 'primary', position: 'bottom' });
    await t.present();
  }

  async error(message: string): Promise<void> {
    const t = await this.toasts.create({ message, duration: 4000, color: 'danger', position: 'bottom' });
    await t.present();
  }

  async confirm(header: string, message: string, ok = 'Confirmar'): Promise<boolean> {
    const a = await this.alerts.create({
      header, message,
      buttons: [{ text: 'Volver', role: 'cancel' }, { text: ok, role: 'confirm' }],
    });
    await a.present();
    return (await a.onDidDismiss()).role === 'confirm';
  }

  // Confirmación que pide un texto (por ejemplo, el motivo de una cancelación)
  async prompt(header: string, message: string, placeholder: string, ok = 'Confirmar'): Promise<string | null> {
    const a = await this.alerts.create({
      header, message,
      inputs: [{ name: 'texto', type: 'textarea', placeholder, attributes: { maxlength: 300 } }],
      buttons: [{ text: 'Volver', role: 'cancel' }, { text: ok, role: 'confirm' }],
    });
    await a.present();
    const r = await a.onDidDismiss<{ values: { texto: string } }>();
    return r.role === 'confirm' ? (r.data?.values.texto ?? '').trim() : null;
  }
}
