import { ChangeDetectionStrategy, Component, OnInit, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { IonButton, IonIcon, IonInput, IonItem, IonSelect, IonSelectOption, IonSpinner } from '@ionic/angular';
import { apiError } from '../../core/api/errors';
import { HotelApiService } from '../../core/api/hotel-api.service';
import { VehiculoReserva } from '../../core/api/models';
import { dateTime } from '../../shared/format';
import { NoticeService } from '../../shared/notice.service';

const TIPOS: Record<string, string> = {
  AUTOMOVIL: 'Automóvil', MOTOCICLETA: 'Motocicleta', PICKUP: 'Pick-up', MICROBUS: 'Microbús', OTRO: 'Otro',
};

// Vehículo anunciado: el parqueo va incluido; el encargado ve la placa al registrar la entrada y asigna el espacio
@Component({
  selector: 'app-vehiculos-reserva',
  imports: [FormsModule, IonItem, IonInput, IonSelect, IonSelectOption, IonButton, IonIcon, IonSpinner],
  template: `
    <section class="hc-card">
      @if (cargando()) {
        <div class="hc-center"><ion-spinner /></div>
      } @else {
        @for (v of vehiculos(); track v.idVehiculo) {
          <div class="hc-row vehiculo">
            <span>
              <strong>{{ v.placa }}</strong> · {{ tipo(v.tipoVehiculo) }}
              @if (v.descripcion) { <br /><small class="hc-muted">{{ v.descripcion }}</small> }
              @if (v.espacio) {
                <br /><small class="dentro">En el parqueo: espacio {{ v.espacio }}{{ v.zona ? ' (' + v.zona + ')' : '' }} desde {{ dateTime(v.fechaEntrada) }}</small>
              }
            </span>
            @if (editable() && !v.espacio) {
              <ion-button fill="clear" color="danger" size="small" [disabled]="trabajando()" (click)="eliminar(v)"
                [attr.aria-label]="'Quitar el vehículo ' + v.placa">
                <ion-icon slot="icon-only" name="trash-outline" />
              </ion-button>
            }
          </div>
        } @empty {
          <p class="hc-muted">¿Vienes en carro? Regístralo y el parqueo lo tendrá listo a tu llegada (va incluido en la tarifa).</p>
        }

        @if (editable() && lleno()) {
          <p class="hc-muted">Ya registraste un vehículo por habitación.@if (!todosDentro()) { Si cambias de vehículo, quita el anterior.}</p>
        } @else if (editable()) {
          <form class="hc-form" (ngSubmit)="agregar()">
            <ion-item lines="none">
              <ion-input label="Placa" labelPlacement="stacked" [(ngModel)]="placa" name="placa" maxlength="20"
                autocapitalize="characters" placeholder="BCD-123" />
            </ion-item>
            <ion-item lines="none">
              <ion-select label="Tipo" labelPlacement="stacked" interface="popover" [(ngModel)]="tipoVehiculo" name="tipo">
                @for (t of tipos; track t[0]) { <ion-select-option [value]="t[0]">{{ t[1] }}</ion-select-option> }
              </ion-select>
            </ion-item>
            <ion-item lines="none">
              <ion-input label="Marca, modelo o color (opcional)" labelPlacement="stacked" [(ngModel)]="descripcion"
                name="descripcion" maxlength="60" />
            </ion-item>
            <ion-button type="submit" expand="block" fill="outline" [disabled]="trabajando() || !placa.trim()">
              <ion-icon slot="start" name="car-outline" /> Registrar vehículo
            </ion-button>
          </form>
        }
      }
    </section>
  `,
  styles: `
    .vehiculo { align-items: center; }
    .dentro { color: var(--ion-color-success-shade); }
  `,
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class VehiculosReservaComponent implements OnInit {
  private readonly api = inject(HotelApiService);
  private readonly notice = inject(NoticeService);
  readonly dateTime = dateTime;
  readonly tipos = Object.entries(TIPOS);

  readonly idReserva = input.required<number>();
  // Solo se agregan o quitan mientras la reservación está vigente
  readonly editable = input(true);
  // La BD permite un vehículo por habitación reservada
  readonly maximo = input(1);
  readonly lleno = computed(() => this.vehiculos().length >= Math.max(1, this.maximo()));
  readonly todosDentro = computed(() => this.vehiculos().every((v) => !!v.espacio));
  readonly vehiculos = signal<VehiculoReserva[]>([]);
  readonly cargando = signal(true);
  readonly trabajando = signal(false);
  placa = '';
  tipoVehiculo = 'AUTOMOVIL';
  descripcion = '';

  ngOnInit(): void {
    void this.cargar();
  }

  tipo(codigo: string): string {
    return TIPOS[codigo] ?? codigo;
  }

  async cargar(): Promise<void> {
    try {
      this.vehiculos.set(await this.api.vehiculos(this.idReserva()));
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.cargando.set(false);
    }
  }

  async agregar(): Promise<void> {
    // Misma regla que la BD: letras y números (se ignoran espacios y guiones)
    const placa = this.placa.replace(/[\s-]/g, '').toUpperCase();
    if (!/^[A-Z0-9]{2,10}$/.test(placa)) {
      await this.notice.error('La placa no es válida (letras y números, de 2 a 10 caracteres).');
      return;
    }
    this.trabajando.set(true);
    try {
      this.vehiculos.set(await this.api.registrarVehiculo(this.idReserva(), {
        placa, tipoVehiculo: this.tipoVehiculo, descripcion: this.descripcion.trim() || null,
      }));
      this.placa = '';
      this.descripcion = '';
      await this.notice.ok(`Vehículo ${placa} registrado.`);
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(false);
    }
  }

  async eliminar(v: VehiculoReserva): Promise<void> {
    if (!(await this.notice.confirm('Quitar vehículo', `¿Quitar el vehículo ${v.placa} de tu reservación?`, 'Quitar'))) return;
    this.trabajando.set(true);
    try {
      this.vehiculos.set(await this.api.eliminarVehiculo(this.idReserva(), v.idVehiculo));
    } catch (e) {
      await this.notice.error(apiError(e));
    } finally {
      this.trabajando.set(false);
    }
  }
}
