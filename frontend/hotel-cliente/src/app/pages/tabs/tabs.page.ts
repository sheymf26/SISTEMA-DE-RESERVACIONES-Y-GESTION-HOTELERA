import { ChangeDetectionStrategy, Component } from '@angular/core';
import { IonIcon, IonLabel, IonTabBar, IonTabButton, IonTabs } from '@ionic/angular';
import { TPipe } from '../../core/i18n/t.pipe';

@Component({
  selector: 'app-tabs',
  imports: [TPipe, IonTabs, IonTabBar, IonTabButton, IonIcon, IonLabel],
  template: `
    <ion-tabs>
      <ion-tab-bar slot="bottom">
        <ion-tab-button tab="inicio">
          <ion-icon name="home-outline" aria-hidden="true" />
          <ion-label>{{ 'Inicio' | t }}</ion-label>
        </ion-tab-button>
        <ion-tab-button tab="reservas">
          <ion-icon name="calendar-outline" aria-hidden="true" />
          <ion-label>{{ 'Reservas' | t }}</ion-label>
        </ion-tab-button>
        <ion-tab-button tab="pedidos">
          <ion-icon name="restaurant-outline" aria-hidden="true" />
          <ion-label>{{ 'Pedidos' | t }}</ion-label>
        </ion-tab-button>
        <ion-tab-button tab="cuenta">
          <ion-icon name="person-outline" aria-hidden="true" />
          <ion-label>{{ 'Cuenta' | t }}</ion-label>
        </ion-tab-button>
      </ion-tab-bar>
    </ion-tabs>
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class TabsPage {}
