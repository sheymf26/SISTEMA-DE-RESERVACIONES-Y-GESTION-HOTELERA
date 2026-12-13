import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import {
  CalculoCancelacion, CategoriaMenu, DatosPersona, DatosPerfilFiscal, DisponibilidadTipo, FacturaDetalle, FacturaResumen,
  HabitacionEstadia, LlaveEmitida, LlaveHabitacion, Pagina, PedidoDetalle, Perfil, PerfilFiscal, PoliticaVigente, PreferenciaFactura, ReservaDetalle,
  ReservaResumen, SeguimientoPedido, SolicitudPagoTarjeta, SolicitudPedido, SolicitudReserva, TipoHabitacionPublico,
  SolicitudVehiculo, UnidadTerritorial, VehiculoReserva,
} from './models';

// Todas las llamadas de la app a la API del hotel. Las rutas mis-* solo devuelven datos del huésped de la sesión
@Injectable({ providedIn: 'root' })
export class HotelApiService {
  private readonly http = inject(HttpClient);

  private get<T>(url: string, params?: Record<string, string | number | boolean | null | undefined>): Promise<T> {
    let p = new HttpParams();
    for (const [k, v] of Object.entries(params ?? {})) if (v !== null && v !== undefined && v !== '') p = p.set(k, String(v));
    return firstValueFrom(this.http.get<T>(url, { params: p }));
  }
  private post<T>(url: string, body: unknown): Promise<T> { return firstValueFrom(this.http.post<T>(url, body)); }
  private put<T>(url: string, body: unknown): Promise<T> { return firstValueFrom(this.http.put<T>(url, body)); }
  private delete<T>(url: string): Promise<T> { return firstValueFrom(this.http.delete<T>(url)); }

  // Cuenta (sin sesión)
  registrar(persona: DatosPersona, nombreUsuario: string, password: string) {
    return this.post<{ idCliente: number }>('/api/auth/registro', { persona, nombreUsuario, password });
  }
  recuperarPassword(login: string) { return this.post<void>('/api/auth/recuperar-password', { login, origen: 'APP' }); }
  restablecerPassword(token: string, passwordNueva: string) {
    return this.post<void>('/api/auth/restablecer-password', { token, passwordNueva });
  }

  // Cuenta (con sesión)
  perfil() { return this.get<Perfil>('/api/perfil'); }
  editarPerfil(datos: { nombre: string; apellidos: string; correo: string; telefono: string | null }) {
    return this.put<Perfil>('/api/perfil', datos);
  }
  cambiarPassword(passwordActual: string, passwordNueva: string) {
    return this.post<void>('/api/auth/cambiar-password', { passwordActual, passwordNueva, confirmacion: passwordNueva });
  }
  subirFoto(archivo: File) {
    const form = new FormData();
    form.append('archivo', archivo);
    return this.post<Perfil>('/api/perfil/foto', form);
  }
  foto() { return firstValueFrom(this.http.get('/api/perfil/foto', { responseType: 'blob' })); }

  // Catálogo público
  tiposHabitacion() { return this.get<TipoHabitacionPublico[]>('/api/catalogo/tipos-habitacion'); }
  disponibilidad(fechaEntrada: string, fechaSalida: string, personas: number) {
    return this.get<DisponibilidadTipo[]>('/api/disponibilidad', { fechaEntrada, fechaSalida, personas });
  }
  politicaVigente() { return this.get<PoliticaVigente>('/api/politicas-cancelacion/vigente'); }
  menu() { return this.get<CategoriaMenu[]>('/api/menu'); }
  territorio(provincia?: string, canton?: string) {
    return this.get<UnidadTerritorial[]>('/api/territorio-fiscal', { provincia, canton });
  }

  // Reservaciones propias
  misReservas(pagina = 1, estado?: string) {
    return this.get<Pagina<ReservaResumen>>('/api/mis-reservas', { pagina, tamano: 50, estado });
  }
  reserva(id: number) { return this.get<ReservaDetalle>(`/api/mis-reservas/${id}`); }
  crearReserva(solicitud: SolicitudReserva) { return this.post<ReservaDetalle>('/api/mis-reservas', solicitud); }
  pagar(id: number, pago: SolicitudPagoTarjeta) { return this.post<ReservaDetalle>(`/api/mis-reservas/${id}/pagos`, pago); }
  aplicarCodigo(id: number, codigo: string) {
    return this.post<ReservaDetalle>(`/api/mis-reservas/${id}/descuento`, { codigo });
  }
  simularCancelacion(id: number) { return this.get<CalculoCancelacion>(`/api/mis-reservas/${id}/cancelacion`); }
  cancelar(id: number, motivo: string, metodoReembolso: string) {
    return this.post<CalculoCancelacion>(`/api/mis-reservas/${id}/cancelacion`, { motivo, metodoReembolso });
  }
  preferenciaFactura(id: number, preferencia: PreferenciaFactura) {
    return this.put<PreferenciaFactura>(`/api/mis-reservas/${id}/facturacion`, preferencia);
  }

  // Llave digital (solo el titular, después del check-in) y vehículo para el parqueo
  llaves(id: number) { return this.get<LlaveHabitacion[]>(`/api/mis-reservas/${id}/llaves`); }
  emitirLlave(id: number, idLinea: number) { return this.post<LlaveEmitida>(`/api/mis-reservas/${id}/llaves/${idLinea}`, {}); }
  revocarLlave(id: number, idTarjeta: number) {
    return this.post<void>(`/api/mis-reservas/${id}/llaves/tarjetas/${idTarjeta}/revocacion`, {});
  }
  vehiculos(id: number) { return this.get<VehiculoReserva[]>(`/api/mis-reservas/${id}/vehiculos`); }
  registrarVehiculo(id: number, vehiculo: SolicitudVehiculo) {
    return this.post<VehiculoReserva[]>(`/api/mis-reservas/${id}/vehiculos`, vehiculo);
  }
  eliminarVehiculo(id: number, idVehiculo: number) { return this.delete<VehiculoReserva[]>(`/api/mis-reservas/${id}/vehiculos/${idVehiculo}`); }

  // Servicio a la habitación
  habitacionesEstadia() { return this.get<HabitacionEstadia[]>('/api/mis-pedidos/habitaciones'); }
  misPedidos(soloActivos: boolean) {
    return this.get<Pagina<SeguimientoPedido>>('/api/mis-pedidos', { soloActivos, tamano: 50 });
  }
  pedido(id: number) { return this.get<PedidoDetalle>(`/api/mis-pedidos/${id}`); }
  crearPedido(solicitud: SolicitudPedido) { return this.post<PedidoDetalle>('/api/mis-pedidos', solicitud); }
  cancelarPedido(id: number, motivo: string) { return this.post<PedidoDetalle>(`/api/mis-pedidos/${id}/cancelacion`, { motivo }); }

  // Facturación
  misFacturas() { return this.get<Pagina<FacturaResumen>>('/api/mis-facturas', { tamano: 50 }); }
  factura(id: number) { return this.get<FacturaDetalle>(`/api/mis-facturas/${id}`); }
  facturaXml(id: number) { return firstValueFrom(this.http.get(`/api/mis-facturas/${id}/xml`, { responseType: 'blob' })); }
  misDatosFiscales() { return this.get<PerfilFiscal | null>('/api/mis-datos-fiscales'); }
  guardarDatosFiscales(datos: DatosPerfilFiscal) { return this.put<PerfilFiscal>('/api/mis-datos-fiscales', datos); }
}
