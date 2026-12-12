import { positiveMoneyError, nonNegativeMoneyError } from '../../../shared/money';
import { textError } from '../../../shared/validation';
import { HttpClient } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, OnInit, inject, output, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiAction } from '../../../shared/action';
import { DialogComponent } from '../../../shared/dialog/dialog.component';
import { CrcPipe } from '../../../shared/format';

interface RoomType {
  idTipoHabitacion: number;
  nombre: string;
  capacidadBase: number;
  capacidadMaxima: number;
  cantidadCamas: number | null;
  tipoCama: string | null;
  metrosCuadrados: number | null;
  precioNoche: number;
  precioPersonaExtra: number;
  codigoCabys: string | null;
  descripcion: string | null;
  activo: boolean;
}

// Tarifas de cada tipo de habitación. Un cambio de más del 15 % hecho por alguien que no es
// el Jefe General queda pendiente de aprobación (la API responde 409 con la solicitud creada)
@Component({
  selector: 'app-room-rates',
  standalone: true,
  imports: [FormsModule, CrcPipe, DialogComponent],
  template: `
    <app-dialog title="Tarifas por tipo de habitación" width="720px" [busy]="action.busy()" (closed)="closed.emit()">
      <p class="muted">El precio nuevo solo aplica a reservaciones futuras. Si cambia más del 15 %, el cambio queda pendiente del Jefe General.</p>
      @if (editing(); as t) {
        <form (ngSubmit)="save(t)">
          <h3>{{ t.nombre }}</h3>
          <fieldset class="grid" [disabled]="action.busy()">
            <label>Precio por noche (₡) <input type="number" name="night" [(ngModel)]="night" min="1" step="0.01" required /></label>
            <label>Persona extra (₡) <input type="number" name="extra" [(ngModel)]="extra" min="0" step="0.01" required /></label>
            <label class="span">Motivo del cambio <textarea name="reason" [(ngModel)]="reason" maxlength="500"
              placeholder="Opcional; el Jefe General lo verá si el cambio requiere aprobación"></textarea></label>
          </fieldset>
          @if (action.error()) {<p role="alert">{{ action.error() }}</p>}
          <div class="actions">
            <button type="button" (click)="editing.set(null)" [disabled]="action.busy()">Volver</button>
            <button class="primary" type="submit" [disabled]="action.busy()">Guardar</button>
          </div>
        </form>
      } @else {
        <table>
          <thead><tr><th>Tipo</th><th class="num">Por noche</th><th class="num">Persona extra</th><th></th></tr></thead>
          <tbody>
            @for (t of types(); track t.idTipoHabitacion) {
              <tr>
                <td>{{ t.nombre }}<div class="muted">{{ t.capacidadBase }} a {{ t.capacidadMaxima }} personas{{ t.activo ? '' : ' · inactivo' }}</div></td>
                <td class="num">{{ t.precioNoche | crc }}</td>
                <td class="num">{{ t.precioPersonaExtra | crc }}</td>
                <td><button type="button" class="link" (click)="edit(t)">Cambiar</button></td>
              </tr>
            } @empty {
              <tr><td colspan="4" class="muted">{{ action.busy() ? 'Cargando…' : 'Sin tipos de habitación.' }}</td></tr>
            }
          </tbody>
        </table>
        @if (action.notice()) {<p class="message" role="status">{{ action.notice() }}</p>}
        @if (action.error()) {<p role="alert">{{ action.error() }}</p>}
      }
    </app-dialog>
  `,
  styleUrl: './room-rates.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class RoomRatesComponent implements OnInit {
  private readonly http = inject(HttpClient);
  readonly closed = output<void>();
  readonly action = new ApiAction();
  readonly types = signal<RoomType[]>([]);
  readonly editing = signal<RoomType | null>(null);
  night = 0;
  extra = 0;
  reason = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.action.run(async () =>
      this.types.set(await firstValueFrom(this.http.get<RoomType[]>('/api/tipos-habitacion', { params: { incluirInactivos: true } }))),
    );
  }

  edit(type: RoomType): void {
    this.action.reset();
    this.night = type.precioNoche;
    this.extra = type.precioPersonaExtra;
    this.reason = '';
    this.editing.set(type);
  }

  async save(t: RoomType): Promise<void> {
    const error = positiveMoneyError(this.night) ?? nonNegativeMoneyError(this.extra) ?? textError(this.reason, 'el motivo', 500, false);
    if (error) return this.action.fail(error);
    // El PUT reemplaza el tipo completo: se envían sus datos actuales con las tarifas nuevas
    const ok = await this.action.run(
      () =>
        firstValueFrom(
          this.http.put(`/api/tipos-habitacion/${t.idTipoHabitacion}`, {
            nombre: t.nombre,
            capacidadBase: t.capacidadBase,
            capacidadMaxima: t.capacidadMaxima,
            cantidadCamas: t.cantidadCamas ?? 1,
            tipoCama: t.tipoCama ?? 'MATRIMONIAL',
            precioNoche: this.night,
            precioPersonaExtra: this.extra,
            metrosCuadrados: t.metrosCuadrados,
            codigoCabys: t.codigoCabys,
            descripcion: t.descripcion,
            motivoCambio: this.reason.trim() || null,
          }),
        ),
      `Tarifa de ${t.nombre} actualizada.`,
    );
    if (ok) {
      const notice = this.action.notice();
      this.editing.set(null);
      await this.load();
      this.action.notice.set(notice);
    }
  }
}
