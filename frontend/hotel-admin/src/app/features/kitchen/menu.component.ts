import { textError, integerError } from '../../shared/validation';
import { positiveMoneyError } from '../../shared/money';
import {
  ChangeDetectionStrategy,
  Component,
  OnInit,
  computed,
  inject,
  signal,
} from '@angular/core';
import { FormsModule } from '@angular/forms';
import { firstValueFrom } from 'rxjs';
import { ApiSessionService } from '../../core/session/api-session.service';
import { ApiAction } from '../../shared/action';
import { DialogComponent } from '../../shared/dialog/dialog.component';
import { CrcPipe } from '../../shared/format';
import { KitchenApiService, MenuCategory, MenuProduct, ProductData } from './kitchen-api.service';
import { menuPhoto } from './menu-photos';

// Menú del restaurante: categorías, productos, precios, existencias y disponibilidad
@Component({
  selector: 'app-menu',
  standalone: true,
  imports: [FormsModule, CrcPipe, DialogComponent],
  templateUrl: './menu.component.html',
  styleUrl: './menu.component.scss',
  changeDetection: ChangeDetectionStrategy.OnPush,
})
export class MenuComponent implements OnInit {
  readonly photo = menuPhoto;
  private readonly api = inject(KitchenApiService);
  private readonly session = inject(ApiSessionService);
  readonly list = new ApiAction();
  readonly form = new ApiAction();
  readonly categories = signal<MenuCategory[]>([]);
  readonly products = signal<MenuProduct[]>([]);
  readonly loaded = signal(false);
  readonly category = signal<number | null>(null);
  readonly text = signal('');
  readonly editingCategory = signal<MenuCategory | 'new' | null>(null);
  readonly editingProduct = signal<MenuProduct | 'new' | null>(null);
  readonly canCreate = computed(() => this.session.can('puedeCrear', 'COCINA'));
  readonly canEdit = computed(() => this.session.can('puedeEditar', 'COCINA'));
  readonly visible = computed(() => {
    const text = this.text().trim().toLowerCase();
    return this.products().filter(
      (p) =>
        (this.category() === null || p.idCategoria === this.category()) &&
        (!text || p.nombre.toLowerCase().includes(text) || (p.descripcion ?? '').toLowerCase().includes(text)),
    );
  });
  categoryName = '';
  categoryActive = true;
  product: ProductData = this.emptyProduct();
  stockControl = false;
  priceReason = '';

  ngOnInit(): void {
    void this.load();
  }

  async load(): Promise<void> {
    await this.list.run(async () => {
      const [categories, products] = await Promise.all([
        firstValueFrom(this.api.categories()),
        firstValueFrom(this.api.products(null)),
      ]);
      this.categories.set(categories);
      this.products.set(products);
      this.loaded.set(true);
    });
  }

  editCategory(category: MenuCategory | 'new'): void {
    this.categoryName = category === 'new' ? '' : category.nombre;
    this.categoryActive = category === 'new' ? true : category.activa;
    this.form.reset();
    this.editingCategory.set(category);
  }

  async saveCategory(): Promise<void> {
    const current = this.editingCategory();
    const name = this.categoryName.trim();
    if (!current) return;
    const error = textError(name, 'el nombre de la categoría', 50);
    if (error) return this.form.fail(error);
    const ok = await this.form.run(() =>
      current === 'new'
        ? firstValueFrom(this.api.createCategory(name, this.categoryActive))
        : firstValueFrom(this.api.updateCategory(current.idCategoria, name, this.categoryActive)),
    );
    if (ok) {
      this.editingCategory.set(null);
      void this.load();
    }
  }

  editProduct(product: MenuProduct | 'new'): void {
    this.product =
      product === 'new'
        ? { ...this.emptyProduct(), idCategoria: this.category() ?? this.categories()[0]?.idCategoria ?? 0 }
        : {
            idCategoria: product.idCategoria,
            nombre: product.nombre,
            descripcion: product.descripcion,
            precio: product.precio,
            minutosPreparacion: product.minutosPreparacion,
            stock: product.stock,
            codigoCabys: product.codigoCabys,
            disponible: product.disponible,
          };
    this.stockControl = this.product.stock !== null;
    this.priceReason = '';
    this.form.reset();
    this.editingProduct.set(product);
  }

  async saveProduct(): Promise<void> {
    const current = this.editingProduct();
    const p = this.product;
    if (!current) return;
    if (!p.idCategoria || !p.nombre.trim()) return this.form.fail('Indica la categoría y el nombre.');
    const error = textError(p.nombre, 'el nombre del producto', 80) ?? textError(p.descripcion, 'la descripción', 300, false) ?? positiveMoneyError(p.precio) ?? integerError(p.minutosPreparacion, 'Minutos de preparación', 1, 180) ?? (this.stockControl ? integerError(p.stock, 'Existencias', 0, 2147483647) : null) ?? textError(this.priceReason, 'el motivo', 500, false);
    if (error) return this.form.fail(error);
    const cabys = p.codigoCabys?.trim() || null;
    if (cabys && !/^\d{13}$/.test(cabys)) return this.form.fail('El código CABYS tiene 13 dígitos.');
    const value: ProductData = {
      ...p,
      nombre: p.nombre.trim(),
      descripcion: p.descripcion?.trim() || null,
      codigoCabys: cabys,
      stock: this.stockControl ? p.stock : null,
      motivoCambio: this.priceChanged() ? this.priceReason.trim() || null : null,
    };
    const ok = await this.form.run(() =>
      current === 'new'
        ? firstValueFrom(this.api.createProduct(value))
        : firstValueFrom(this.api.updateProduct(current.idProducto, value)),
    );
    if (ok) {
      this.editingProduct.set(null);
      void this.load();
    }
  }

  // Un cambio de precio de más del 15 % queda pendiente del Jefe General; el motivo lo acompaña
  priceChanged(): boolean {
    const current = this.editingProduct();
    return !!current && current !== 'new' && Number(this.product.precio) !== current.precio;
  }

  async toggle(product: MenuProduct): Promise<void> {
    const ok = await this.list.run(() => firstValueFrom(this.api.setAvailable(product.idProducto, !product.disponible)));
    if (ok)
      this.products.update((list) =>
        list.map((p) => (p.idProducto === product.idProducto ? { ...p, disponible: !p.disponible } : p)),
      );
  }

  private emptyProduct(): ProductData {
    return {
      idCategoria: 0,
      nombre: '',
      descripcion: '',
      precio: 0,
      minutosPreparacion: 15,
      stock: null,
      codigoCabys: '',
      disponible: true,
    };
  }
}
