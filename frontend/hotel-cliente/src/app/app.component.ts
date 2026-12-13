import { ChangeDetectionStrategy, Component } from '@angular/core';
import { IonApp, IonRouterOutlet } from '@ionic/angular';
import { addIcons } from 'ionicons';
import {
  addOutline, alertCircleOutline, arrowForwardOutline, bedOutline, calendarOutline, cardOutline, carOutline, cartOutline,
  checkmarkCircleOutline, chevronForwardOutline, closeCircleOutline, documentTextOutline, downloadOutline,
  expandOutline, eyeOffOutline, eyeOutline, homeOutline, keyOutline, languageOutline, logOutOutline, navigateOutline, mailOutline, peopleOutline,
  personCircleOutline, personOutline, phonePortraitOutline, receiptOutline, refreshOutline, removeOutline, restaurantOutline,
  searchOutline, timeOutline,
  trashOutline, walletOutline,
} from 'ionicons/icons';

@Component({
  selector: 'app-root',
  imports: [IonApp, IonRouterOutlet],
  template: '<ion-app><ion-router-outlet /></ion-app>',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class AppComponent {
  constructor() {
    // Solo se empaquetan los íconos que usa la app
    addIcons({
      addOutline, alertCircleOutline, arrowForwardOutline, bedOutline, calendarOutline, cardOutline, carOutline, cartOutline,
      checkmarkCircleOutline, chevronForwardOutline, closeCircleOutline, documentTextOutline, downloadOutline,
      expandOutline, eyeOffOutline, eyeOutline, homeOutline, keyOutline, languageOutline, logOutOutline, navigateOutline, mailOutline, peopleOutline,
      personCircleOutline, personOutline, phonePortraitOutline, receiptOutline, refreshOutline, removeOutline, restaurantOutline,
  searchOutline, timeOutline,
      trashOutline, walletOutline,
    });
  }
}
